namespace Lara\Test;

use namespace HH\Lib\Str;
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
}
