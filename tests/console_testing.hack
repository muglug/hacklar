namespace Lara\Test;

use namespace HH\Lib\Str;
use type HH\Lib\Ref;
use type Illuminate\Console\Application as ConsoleApplication;
use type Illuminate\Foundation\Console\Kernel;
use namespace Lara;

<<__EntryPoint>>
async function console_testing_tests(): Awaitable<void> {
    $console = new \Illuminate\Console\Application();
    $console->interactive('greet [LABEL]', 0, 1, async ($args, $io) ==> {
        $name = await $io->ask(
            'Name?',
            'guest',
            $answer ==> Str\length($answer) < 2 ? 'Name is too short' : null,
        );
        $password = await $io->secret('Passphrase?', 'default');
        await $io->line(($args[0] ?? 'Hello').' '.$name);
        if ($password !== 'default')
            await $io->error('Used supplied passphrase');
    });
    $console->command('fail', 0, 0, async $_ ==> {
        throw new Lara\CommandFailed('Unable to complete command');
    });
    $console->interactive('deferred', 0, 0, async ($_, $io) ==> {
        $io->deferred()->push(() ==> $io->line('second'));
        await $io->line('first');
    });

    $scripted = await Lara\Testing\ConsoleCommand::run(
        $console,
        vec['greet', 'Hello there'],
        "x\nOperator\ntest-secret\n",
    );
    $scripted->assertSuccessful()
        ->assertOutputContains('Name? [guest]')
        ->assertOutputContains('Passphrase?')
        ->assertOutputContains('Hello there Operator')
        ->assertErrorContains('Name is too short')
        ->assertErrorContains('Used supplied passphrase');
    invariant(
        !Str\contains($scripted->output.$scripted->errors, 'test-secret'),
        'Test handles keep password input out of output',
    );

    $again = await Lara\Testing\ConsoleCommand::run(
        $console,
        vec['greet', '--quiet'],
    );
    $again->assertNoOutput()->assertSuccessful();
    $usage = await Lara\Testing\ConsoleCommand::run(
        $console,
        vec['greet', 'one', 'two'],
    );
    $usage->assertExitCode(2)->assertErrorContains('Usage: greet');
    $failure = await Lara\Testing\ConsoleCommand::run($console, vec['fail']);
    $failure->assertExitCode(1)
        ->assertErrorContains('Unable to complete command');
    $pending =
        await Lara\Testing\ConsoleCommand::run($console, vec['deferred']);
    $pending->assertSuccessful()->assertOutputContains("first\nsecond\n");
    await console_kernel_contract();
}

async function console_kernel_contract(): Awaitable<void> {
    $trace = new Ref<vec<string>>(vec[]);
    $termination = new Ref<vec<(vec<string>, int)>>(vec[]);
    $kernel = new Kernel(
        () ==> {
            $trace->value[] = 'bootstrap';
            $console = new ConsoleApplication();
            $console->options(
                'check [--workers=N] [VALUE]',
                0,
                1,
                dict['workers' => Lara\OptionType::VALUE],
                async $input ==> {
                    $workers = $input->integer('workers', 1, 1, 4);
                    $trace->value[] = 'handler';
                    $input->io->deferred()->push(async () ==> {
                        $trace->value[] = 'deferred';
                    });
                    await $input->io->line(
                        (string)$workers.' '.($input->arguments[0] ?? ''),
                        1,
                    );
                },
            );
            return $console;
        },
        async ($input, $status) ==> {
            $trace->value[] = 'terminate';
            $termination->value[] = tuple($input, $status);
        },
    );
    $kernel->bootstrap();
    $kernel->bootstrap();

    $arguments = vec['-v', 'check', '--workers=2', '--', '--literal'];
    $success = await Lara\Testing\ConsoleCommand::run($kernel, $arguments);
    $success->assertSuccessful()->assertOutputContains("2 --literal\n");
    $invalid = vec['check', '--workers=0'];
    $failure = await Lara\Testing\ConsoleCommand::run($kernel, $invalid);
    $failure->assertExitCode(2)->assertErrorContains('Invalid --workers value');
    invariant(
        $trace->value ===
            vec['bootstrap', 'handler', 'deferred', 'terminate', 'terminate'] &&
            $termination->value ===
                vec[tuple($arguments, 0), tuple($invalid, 2)],
        'A single registry preserves argument parsing, output and deferred order across runs',
    );
}
