namespace Hacklar\Test;

use namespace HH\Lib\Str;
use type HH\Lib\Ref;
use type Illuminate\Console\Application as ConsoleApplication;
use type Illuminate\Console\Events\{CommandFinished, CommandStarting};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernelContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\ServiceProvider;
use type Illuminate\Foundation\Console\Kernel;
use namespace Hacklar;
use function Hacklar\Test\Support\artisan;

// Run an argument vector through a console kernel with scripted input and
// separate output and error handles, then terminate it as the console
// entry point does. Returns the status, output and error output.
async function console_scripted_run(
    ConsoleKernelContract $kernel,
    vec<string> $arguments,
    ?string $input = null,
): Awaitable<(int, string, string)> {
    $output = new \HH\Lib\IO\MemoryHandle();
    $errors = new \HH\Lib\IO\MemoryHandle();
    $io = \Illuminate\Console\OutputStyle::scripted(
        new \HH\Lib\IO\MemoryHandle($input ?? ''),
        $output,
        $errors,
        $input is nonnull,
    );
    $code = await $kernel->handle($arguments, $io);
    await $kernel->terminate($arguments, $code);
    return tuple($code, $output->getBuffer(), $errors->getBuffer());
}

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
        throw new Hacklar\CommandFailed('Unable to complete command');
    });
    $console->interactive('deferred', 0, 0, async ($_, $io) ==> {
        $io->deferred()->push(() ==> $io->line('second'));
        await $io->line('first');
    });

    list($code, $output, $errors) = await console_scripted_run(
        new Kernel(() ==> $console),
        vec['greet', 'Hello there'],
        "x\nOperator\ntest-secret\n",
    );
    invariant(
        $code === 0 &&
            Str\contains($output, 'Name? [guest]') &&
            Str\contains($output, 'Passphrase?') &&
            Str\contains($output, 'Hello there Operator') &&
            Str\contains($errors, 'Name is too short') &&
            Str\contains($errors, 'Used supplied passphrase') &&
            !Str\contains($output.$errors, 'test-secret'),
        'Scripted input answers prompts and keeps password input out of output',
    );

    await artisan($console, vec['greet', 'Hello there'])
        ->expectsQuestion('Name?', 'Operator')
        ->expectsQuestion('Passphrase?', 'test-secret')
        ->expectsOutput('Hello there Operator')
        ->expectsOutput('Used supplied passphrase')
        ->assertSuccessful()
        ->run();
    await artisan($console, vec['greet', '--quiet'])
        ->expectsQuestion('Name?', 'Operator')
        ->expectsQuestion('Passphrase?', 'default')
        ->doesntExpectOutput()
        ->assertSuccessful()
        ->run();
    await artisan($console, vec['greet', 'one', 'two'])
        ->assertExitCode(2)
        ->expectsOutputToContain('Usage: greet')
        ->run();
    await artisan($console, vec['fail'])
        ->assertExitCode(1)
        ->expectsOutputToContain('Unable to complete command')
        ->run();
    $pending = artisan($console, vec['deferred'])->assertSuccessful();
    await $pending->run();
    invariant(
        Str\contains($pending->output(), "first\nsecond\n"),
        'Deferred output follows the command output',
    );
    await console_kernel_contract();
    await console_kernel_calls();
    await console_command_helpers();
    await configured_console_routes_contract();
    await console_command_event_output();
    await console_command_event_statuses();
}

final class ConsoleRouteSteps {
    public vec<string> $events = vec[];
    public int $attempts = 0;
}

final class ConsoleRouteTestProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->get<ConsoleRouteSteps>()->events[] = 'register';
    }

    <<__Override>>
    public function boot(): void {
        $this->app->get<ConsoleRouteSteps>()->events[] = 'boot';
    }
}

function console_primary_route(
    ConsoleApplication $console,
    Container $services,
): void {
    $services->get<ConsoleRouteSteps>()->events[] = 'compiled';
    $console->options(
        'file:inspect [--workers=N] TOKEN',
        1,
        1,
        dict['workers' => Hacklar\OptionType::VALUE],
        async $input ==> {
            $workers = $input->integerBetween('workers', 1, 1, 4);
            await $input->io
                ->line((string)$workers.' '.$input->arguments[0], 1);
        },
    );
}

function console_retry_route(
    ConsoleApplication $console,
    Container $services,
): void {
    $steps = $services->get<ConsoleRouteSteps>();
    $steps->attempts++;
    if ($steps->attempts === 1) {
        $console->command('file:partial', 0, 0, async $_ ==> {});
        $console->options(
            'base [--other]',
            0,
            0,
            dict[
                'other' => Hacklar\OptionType::FLAG,
            ],
            async $_ ==> {},
        );
    }
    $steps->events[] = 'recovered';
    $console->interactive('file:retry', 0, 0, async ($_, $io) ==> {
        await $io->line('recovered');
    });
}

async function configured_console_routes_contract(): Awaitable<void> {
    $steps = new ConsoleRouteSteps();
    $primary = console_primary_route<>;
    $builder = Application::configure()
        ->withServices($services ==> {
            $services->instance<ConsoleRouteSteps>($steps);
            $services->singleton<ConsoleApplication>($_ ==> {
                $steps->events[] = 'base registry';
                $console = new ConsoleApplication();
                $console->interactive('base TOKEN', 1, 1, async (
                    $args,
                    $io,
                ) ==> {
                    await $io->line($args[0]);
                });
                return $console;
            });
        })
        ->withProviders(vec[ConsoleRouteTestProvider::class])
        ->withRouting(null, shape('commands' => $primary))
        ->withCommands(vec[$primary, console_retry_route<>]);
    $app = $builder->create();
    $kernel = $app->get<ConsoleKernelContract>();
    invariant(
        $kernel === $app->get<Kernel>() &&
            $steps->events === vec[] &&
            !$app->isBooted(),
        'Resolving the console kernel leaves the provider stages and registry pending',
    );

    try {
        $kernel->bootstrap();
        invariant_violation('A duplicate command must fail its route loader');
    } catch (\HH\InvariantException $failure) {
        invariant(
            $failure->getMessage() === 'Invalid or duplicate command' &&
                $steps->events ===
                    vec['register', 'boot', 'base registry', 'compiled'],
            'Provider boot precedes the base registry and each compiled file',
        );
    }

    $registry = $app->get<ConsoleApplication>();
    await artisan($registry, vec['file:partial'])->assertExitCode(2)->run();
    await artisan($registry, vec['base', '--', '--literal'])
        ->assertSuccessful()
        ->expectsOutput('--literal')
        ->run();

    await artisan(
        $kernel,
        vec['-v', 'file:inspect', '--workers=2', '--', '--literal'],
    )
        ->assertSuccessful()
        ->expectsOutput('2 --literal')
        ->run();
    await artisan($kernel, vec['file:retry'])
        ->assertSuccessful()
        ->expectsOutput('recovered')
        ->run();

    $late = (ConsoleApplication $console, Container $_services) ==> {
        $steps->events[] = 'late';
        $console->interactive('file:late', 0, 0, async ($_, $io) ==> {
            await $io->line('late');
        });
    };
    $builder->withRouting(null, shape('commands' => vec[$primary, $late]))
        ->withCommands(vec[$late, console_retry_route<>]);
    await artisan($kernel, vec['file:late'])
        ->assertSuccessful()
        ->expectsOutput('late')
        ->run();
    $kernel->bootstrap();
    invariant(
        $steps->attempts === 2 &&
            $steps->events ===
                vec[
                    'register',
                    'boot',
                    'base registry',
                    'compiled',
                    'recovered',
                    'late',
                ] &&
            $app->get<ConsoleApplication>() === $registry,
        'A failed file retries without replacing the registry or replaying any successful loader',
    );
}

async function console_kernel_calls(): Awaitable<void> {
    $kernel = new Kernel(() ==> new ConsoleApplication());
    $kernel->command('greet NAME', async ($_, $args) ==> {
        invariant($args === vec['Ada'], 'Arguments reach the closure command');
    });
    $kernel->getArtisan()->interactive('echo TEXT', 1, 1, ($args, $io) ==> {
        return $io->line('said '.$args[0]);
    });
    $greeted = await $kernel->call('greet', vec['Ada']);
    $echoed = await $kernel->call('echo', vec['hello']);
    $output = $kernel->output();
    $missing = await $kernel->call('missing');
    $own = new \HH\Lib\IO\MemoryHandle();
    await $kernel->call(
        'echo',
        vec['mine'],
        \Illuminate\Console\OutputStyle::scripted(
            new \HH\Lib\IO\MemoryHandle(),
            $own,
            $own,
            false,
        ),
    );
    invariant(
        $own->getBuffer() === "said mine\n" && $kernel->output() === '',
        'A caller-supplied buffer receives the output',
    );
    invariant(
        $greeted === 0 &&
            $echoed === 0 &&
            $output === "said hello\n" &&
            $missing === 2 &&
            $kernel->all() ===
                dict['greet' => 'greet NAME', 'echo' => 'echo TEXT'] &&
            $kernel->getArtisan()->has('echo') &&
            !$kernel->getArtisan()->has('missing'),
        'Kernel call runs commands and captures their output',
    );
    $slow = new \HH\Lib\Ref(vec<string>[]);
    $kernel->whenCommandLifecycleIsLongerThan(
        0,
        ($_started, $input, $status) ==> {
            $slow->value[] = \HH\Lib\C\firstx($input).':'.(string)$status;
        },
    );
    $kernel->whenCommandLifecycleIsLongerThan(
        60000,
        ($_, $_, $_) ==> {
            $slow->value[] = 'never';
        },
    );
    $status = await $kernel->call('greet', vec['Ada']);
    $during = $kernel->commandStartedAt();
    \usleep(2000);
    await $kernel->terminate(vec['greet', 'Ada'], $status);
    invariant(
        $during is nonnull &&
            $kernel->commandStartedAt() is null &&
            $slow->value === vec['greet:0'],
        'Slow command handlers run at termination',
    );
    $replacement = new ConsoleApplication();
    $kernel->setArtisan($replacement);
    invariant(
        $kernel->getArtisan() === $replacement && $kernel->all() === dict[],
        'setArtisan replaces the console application',
    );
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
                dict['workers' => Hacklar\OptionType::VALUE],
                async $input ==> {
                    $workers = $input->integerBetween('workers', 1, 1, 4);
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
    list($code, $output, $_) = await console_scripted_run($kernel, $arguments);
    invariant(
        $code === 0 && Str\contains($output, "2 --literal\n"),
        'The kernel runs the parsed command',
    );
    $invalid = vec['check', '--workers=0'];
    list($code, $_, $errors) = await console_scripted_run($kernel, $invalid);
    invariant(
        $code === 2 && Str\contains($errors, 'Invalid --workers value'),
        'Invalid options fail with a usage status',
    );
    invariant(
        $trace->value ===
            vec['bootstrap', 'handler', 'deferred', 'terminate', 'terminate'] &&
            $termination->value ===
                vec[tuple($arguments, 0), tuple($invalid, 2)],
        'A single registry preserves argument parsing, output and deferred order across runs',
    );
}

async function console_command_event_output(): Awaitable<void> {
    $console = new ConsoleApplication();
    $started = new Ref<?CommandStarting>(null);
    $finished = new Ref<?CommandFinished>(null);
    $trace = new Ref<vec<string>>(vec[]);
    $console->events()->listen(async $event ==> {
        if ($event is CommandStarting) {
            $started->value = $event;
            $trace->value[] = 'starting';
            await $event->output->line('starting', 1);
        } else {
            $finished->value = $event;
            $trace->value[] = 'finished';
            await $event->output->line('finished', 1);
        }
    });
    $console->options(
        'inspect [--count=N] [VALUE]',
        0,
        1,
        dict['count' => Hacklar\OptionType::VALUE],
        async $input ==> {
            $event = $started->value as nonnull;
            invariant(
                $event->output === $input->io &&
                    !$event->output->interactive &&
                    $event->output->verbosity === 1,
                'Listeners see the configured output used by the command',
            );
            $trace->value[] = 'handler';
            $input->io->deferred()->push(async () ==> {
                $trace->value[] = 'deferred';
                await $input->io->line('deferred', 1);
            });
            $count = $input->integerBetween('count', 1, 1, 3);
            $value = $input->arguments[0] ?? '';
            await $input->io->line((string)$count.' '.$value, 1);
        },
    );
    $kernel = new Kernel(
        () ==> $console,
        async ($_arguments, $_status) ==> {
            $trace->value[] = 'terminate';
        },
    );

    $arguments = vec['-v', 'inspect', '--count=2', '-n', '--', '--literal'];
    list($code, $output, $errors) =
        await console_scripted_run($kernel, $arguments, 'scripted');
    $start = $started->value as nonnull;
    $finish = $finished->value as nonnull;
    invariant(
        $code === 0 &&
            $output === "starting\n2 --literal\ndeferred\nfinished\n" &&
            $errors === '' &&
            $start->command === 'inspect' &&
            $finish->command === 'inspect' &&
            $start->input === $arguments &&
            $finish->input === $arguments &&
            $start->output === $finish->output &&
            $finish->exitCode === $code &&
            $trace->value ===
                vec['starting', 'handler', 'deferred', 'finished', 'terminate'],
        'Artisan events bracket command output and retain the original argument vector',
    );
}

async function console_command_event_statuses(): Awaitable<void> {
    $console = new ConsoleApplication();
    $events = new Ref<vec<(string, string, int)>>(vec[]);
    $console->events()->listen(async $event ==> {
        $events->value[] = $event is CommandStarting
            ? tuple('start', $event->command, -1)
            : tuple('finish', $event->command, $event->exitCode);
    });
    $console->command('arity ONE', 1, 1, async $_ ==> {
        invariant_violation('An invalid command must not reach its handler');
    });
    $console->options(
        'option [--known]',
        0,
        0,
        dict['known' => Hacklar\OptionType::FLAG],
        async $_ ==> {
            invariant_violation('Unknown options must not reach the handler');
        },
    );
    $console->command('cancel', 0, 0, async $_ ==> {
        throw new Hacklar\ConsolePromptCancelled();
    });
    $console->command('failure', 0, 0, async $_ ==> {
        throw new Hacklar\CommandFailed('command failed');
    });
    await artisan($console, vec['arity'])
        ->assertExitCode(2)
        ->expectsOutputToContain('Usage: arity')
        ->run();
    await artisan($console, vec['option', '--unknown'])
        ->assertExitCode(2)
        ->expectsOutputToContain('Unknown option --unknown')
        ->run();
    await artisan($console, vec['cancel'])->assertExitCode(130)->run();
    await artisan($console, vec['failure'])
        ->assertExitCode(1)
        ->expectsOutputToContain('command failed')
        ->run();

    foreach (vec[0, 17] as $code) {
        $name = 'exception-'.(string)$code;
        $exception = new \DomainException('unexpected failure', $code);
        $console->command($name, 0, 0, async $_ ==> {
            throw $exception;
        });
        try {
            await artisan($console, vec[$name])->run();
            invariant_violation('Unexpected exceptions must propagate');
        } catch (\DomainException $failure) {
            invariant(
                $failure === $exception,
                'Command completion preserves the thrown exception',
            );
        }
    }

    await artisan($console, vec['help', 'arity'])
        ->assertSuccessful()
        ->expectsOutputToContain('Usage: arity')
        ->run();
    await artisan($console, vec['missing'])->assertExitCode(2)->run();
    invariant(
        $events->value ===
            vec[
                tuple('start', 'arity', -1),
                tuple('finish', 'arity', 2),
                tuple('start', 'option', -1),
                tuple('finish', 'option', 2),
                tuple('start', 'cancel', -1),
                tuple('finish', 'cancel', 130),
                tuple('start', 'failure', -1),
                tuple('finish', 'failure', 1),
                tuple('start', 'exception-0', -1),
                tuple('finish', 'exception-0', 1),
                tuple('start', 'exception-17', -1),
                tuple('finish', 'exception-17', 17),
            ],
        'Every registered command reports its final status through one event pair',
    );
}

final class HelperCommand extends \Illuminate\Console\Command {
    <<__Override>>
    public function register(\Illuminate\Console\Application $_artisan): void {}
}

async function console_command_helpers(): Awaitable<void> {
    $in = new \HH\Lib\IO\MemoryHandle("Ada\nhunter2\nblue\nyes\n");
    $out = new \HH\Lib\IO\MemoryHandle();
    $err = new \HH\Lib\IO\MemoryHandle();
    $io = \Illuminate\Console\OutputStyle::scripted($in, $out, $err, true);
    $quiet = $io->settings(false, -1);
    $debug = $io->settings(false, 3);
    invariant(
        !$io->isQuiet() &&
            !$io->isVerbose() &&
            $quiet->isQuiet() &&
            $debug->isVerbose() &&
            $debug->isVeryVerbose() &&
            $debug->isDebug(),
        'Output styles report their verbosity',
    );
    $writes = new \HH\Lib\IO\MemoryHandle();
    $writer = \Illuminate\Console\OutputStyle::scripted(
        new \HH\Lib\IO\MemoryHandle(),
        $writes,
        new \HH\Lib\IO\MemoryHandle(),
        false,
    );
    $counts = vec[$writer->newLinesWritten()];
    await $writer->write('a');
    $counts[] = $writer->newLinesWritten();
    await $writer->write("b\n\n", true);
    $counts[] = $writer->newLinesWritten();
    await $writer->writeln('c');
    $counts[] = $writer->newLinesWritten();
    await $writer->newLine(2);
    $counts[] = $writer->newLinesWritten();
    await $writer->writeln('hidden', 1);
    $counts[] = $writer->newLinesWritten();
    await $writer->write('verbose', false, 1);
    $counts[] = $writer->newLinesWritten();
    invariant(
        !$writer->newLineWritten() && $writer->getOutput() === $writes,
        'The output style exposes its handle and trailing line state',
    );
    invariant(
        $writes->getBuffer() === "ab\n\n\nc\n\n\n" &&
            $counts === vec[1, 0, 3, 1, 3, 3, 0],
        'Writes track how many line breaks ended the output',
    );
    $command = new HelperCommand();
    invariant(
        $command->arguments() === vec[] && $command->options() === dict[],
        'A fresh command has no input',
    );
    $command->setInput(\Illuminate\Console\CommandInput::parse(
        vec['first', '--force', '--tag=docs'],
        dict[
            'force' => \Hacklar\OptionType::FLAG,
            'tag' => \Hacklar\OptionType::VALUE,
        ],
        $io,
    ));
    $command->setOutput($io);
    invariant(
        $command->argument(0) === 'first' &&
            $command->argument(1) is null &&
            $command->hasArgument(0) &&
            !$command->hasArgument(1) &&
            $command->option('tag') === 'docs' &&
            $command->hasOption('force') &&
            !$command->hasOption('missing') &&
            !$command->isHidden() &&
            $command->setHidden()->isHidden() &&
            !$command->setHidden(false)->isHidden(),
        'Commands read their arguments and options',
    );
    $data = \Illuminate\Console\CommandInput::parse(
        vec['12', '--force', '--tag=docs', '--limit', '7'],
        dict[
            'force' => \Hacklar\OptionType::FLAG,
            'tag' => \Hacklar\OptionType::VALUE,
            'limit' => \Hacklar\OptionType::VALUE,
        ],
        $io,
    );
    invariant(
        $data->all() ===
            dict['force' => '1', 'tag' => 'docs', 'limit' => '7', 0 => '12'] &&
            $data->has('tag', 'force') &&
            $data->missing('other') &&
            $data->filled('limit') &&
            $data->string('tag')->toString() === 'docs' &&
            $data->boolean('force') === true &&
            $data->boolean('other') === false &&
            $data->integer('limit') === 7 &&
            $data->integer(0) === 12 &&
            $data->only(vec['tag', 'limit']) ===
                dict['tag' => 'docs', 'limit' => '7'] &&
            $data->integerBetween('limit', 1, 1, 10) === 7,
        'Command input reads options and arguments as data',
    );
    $name = await $command->ask('Name?', 'nobody');
    $secret = await $command->secret('Password?');
    $colour = await $command->choice('Colour?', vec['red', 'blue'], 'red');
    $sure = await $command->confirm('Sure?', true);
    invariant(
        $name === 'Ada' && $secret === 'hunter2' && $colour === 'blue' && $sure,
        'Commands prompt through their output style',
    );
    await $command->info('info');
    await $command->comment('comment');
    await $command->question('question');
    await $command->line('line');
    await $command->line('styled', 'warning', 0);
    await $command->info('quiet', 1);
    await $command->comment('quiet', 1);
    await $command->question('quiet', 1);
    await $command->warn('quiet', 1);
    await $command->error('quiet', 1);
    await $command->alert('quiet', 1);
    await $command->warn('warned');
    await $command->error('failed');
    await $command->alert('Careful');
    await $command->newLine(2);
    await $command->table(vec['Name', 'Age'], vec[vec['Ada', '36']]);
    $seen = new \HH\Lib\Ref(vec[]);
    await $command->withProgressBar(
        vec[1, 2],
        async ($item, $_bar, $_key) ==> {
            $seen->value[] = $item;
        },
    );
    $text = $out->getBuffer();
    invariant(
        $seen->value === vec[1, 2] &&
            $command->getOutput() === $io &&
            \HH\Lib\Str\contains($text, "info\ncomment\nquestion\nline\n") &&
            \HH\Lib\Str\contains($text, "*     Careful     *\n") &&
            \HH\Lib\Str\contains(
                $text,
                "| Name | Age |\n+------+-----+\n| Ada  | 36  |\n",
            ) &&
            $err->getBuffer() === "styled\nwarned\nfailed\n" &&
            !\HH\Lib\Str\contains($text, 'quiet'),
        'Commands write lines, alerts and tables',
    );
    try {
        $command->fail('Stopped');
    } catch (\Illuminate\Console\ManuallyFailedException $failure) {
        invariant(
            $failure->getMessage() === 'Stopped',
            'fail throws ManuallyFailedException',
        );
    }
    try {
        $command->fail();
    } catch (\Illuminate\Console\ManuallyFailedException $failure) {
        invariant(
            $failure->getMessage() === 'Command failed manually.',
            'fail has a default message',
        );
    }
}
