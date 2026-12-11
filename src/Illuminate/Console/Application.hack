namespace Illuminate\Console;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Console\Events\{CommandFinished, CommandStarting};
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;
use type Hacklar\AfterResponseContext;

case type CommandEvent = CommandStarting | CommandFinished;
type CommandRouteLoader = (function(Application, Container): void);
case type CommandRouteLoaders = CommandRouteLoader | vec<CommandRouteLoader>;

final class Application {
    private dict<string, (function(
        vec<string>,
        \Illuminate\Console\OutputStyle,
    ): Awaitable<void>)> $handlers = dict[];
    private keyset<string> $optionCommands = keyset[];
    private dict<string, string> $usages = dict[];
    private dict<string, (int, int)> $limits = dict[];
    private ?\Hacklar\Ticks $ticks = null;
    private Dispatcher<CommandEvent> $events;
    private ?\HackCompat\Console\SignalRegistry $signalRegistry = null;
    private dict<string, string> $descriptions = dict[];
    private keyset<string> $hiddenCommands = keyset[];
    // The name each added command class registered, so a command can be
    // called by its class name as Laravel's call() allows.
    private dict<string, string> $commandClasses = dict[];
    // The class of the command addCommand() is registering.
    private ?string $registering = null;
    private bool $started = false;
    private Dispatcher<Events\ArtisanStarting> $startingEvents;
    private ?\HH\Lib\IO\MemoryHandle $lastOutput = null;
    // The console application bootstrappers, run for each new application.
    private static vec<(function(Application): void)> $bootstrappers = vec[];

    public function __construct(
        private ?\Illuminate\Log\Logger $logger = null,
        private ?\Illuminate\Console\OutputStyle $io = null,
    ) {
        $this->events = new Dispatcher<CommandEvent>();
        $this->startingEvents = new Dispatcher<Events\ArtisanStarting>();
        $this->bootstrap();
    }

    // Register a console "starting" bootstrapper.
    public static function starting(
        (function(Application): void) $callback,
    ): void {
        self::$bootstrappers[] = $callback;
    }

    protected function bootstrap(): void {
        foreach (self::$bootstrappers as $bootstrapper)
            $bootstrapper($this);
    }

    public static function forgetBootstrappers(): void {
        self::$bootstrappers = vec[];
    }

    // Run a command by name and record its output for output(). A command
    // given without parameters is split as a command line.
    public async function call(
        string $command,
        vec<string> $parameters = vec[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?\Illuminate\Console\OutputStyle $outputBuffer = null,
    ): Awaitable<int> {
        list($command, $input) = $this->parseCommand($command, $parameters);
        $command = $this->commandName($command);
        if (!$this->has($command))
            throw new \Hacklar\CommandFailed(
                'The command "'.$command.'" does not exist.',
                1,
            );
        $buffer = null;
        if ($outputBuffer is null) {
            $buffer = new \HH\Lib\IO\MemoryHandle();
            $outputBuffer = \Illuminate\Console\OutputStyle::scripted(
                new \HH\Lib\IO\MemoryHandle(),
                $buffer,
                $buffer,
                false,
            );
        }
        $this->lastOutput = $buffer;
        return await $this->run($input, $outputBuffer);
    }

    // The command name and the full argument list to run.
    protected function parseCommand(
        string $command,
        vec<string> $parameters,
    ): (string, vec<string>) {
        $input = C\is_empty($parameters)
            ? \HackCompat\Console\CommandLine::split($command)
            : Vec\concat(vec[$command], $parameters);
        return tuple($input[0] ?? '', $input);
    }

    // The output of the last call() that used its own buffer.
    public function output(): string {
        return $this->lastOutput?->getBuffer() ?? '';
    }

    // Add a command: it registers its handler with this application.
    public function addCommand(Command $command): ?Command {
        $previous = $this->registering;
        $this->registering = \get_class($command);
        try {
            $command->register($this);
        } finally {
            $this->registering = $previous;
        }
        return $command;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function add(Command $command): ?Command {
        return $this->addCommand($command);
    }

    // Hack-only: the name a command is registered under, given its name or
    // the class of a command added with addCommand(), as Laravel's call()
    // takes a command class.
    public function commandName(string $command): string {
        if (C\contains_key($this->handlers, $command)) return $command;
        return
            $this->commandClasses[Str\strip_prefix($command, '\\')] ?? $command;
    }

    // Add a command built by the container.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function resolve<<<__Enforceable>> reify T as Command>(): ?Command {
        return $this->addCommand(Container::getInstance()->make<T>());
    }

    // Add the given commands. Laravel also takes class names, which need
    // a reified type argument here; resolve() adds one by type.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function resolveCommands(vec<Command> $commands): this {
        foreach ($commands as $command)
            $this->addCommand($command);
        return $this;
    }

    // The dispatcher of ArtisanStarting, sent before the first command
    // runs; Laravel's Artisan::starting() bootstrappers listen here.
    private function startingEvents(): Dispatcher<Events\ArtisanStarting> {
        return $this->startingEvents;
    }

    // The entry script Artisan subprocesses run, as Laravel's
    // ARTISAN_BINARY constant sets it; this project's is artisan.hack.
    public static string $artisanBinary = 'artisan.hack';

    // The escaped HHVM binary for Artisan subprocesses (Laravel finds the
    // PHP binary). A process running
    // from a bytecode repo passes the repo along, since HHVM cannot
    // compile the source in authoritative mode.
    public static function phpBinary(): string {
        $path = 'hhvm';
        if (\is_link('/proc/self/exe'))
            $path = (string)\readlink('/proc/self/exe');
        $binary = \Illuminate\Support\ProcessUtils::escapeArgument($path);
        $authoritative = \ini_get('hhvm.repo.authoritative');
        if ($authoritative !== '1' && $authoritative !== 'true') return $binary;
        $flags = vec[
            '-vRepo.Authoritative=true',
            '-vRepo.Path='.(string)\ini_get('hhvm.repo.path'),
            '-vServer.SourceRoot='.(string)\ini_get('hhvm.server.source_root'),
        ];
        return $binary.
            ' '.
            Str\join(
                Vec\map(
                    $flags,
                    $flag ==>
                        \Illuminate\Support\ProcessUtils::escapeArgument($flag),
                ),
                ' ',
            );
    }

    public static function artisanBinary(): string {
        return \Illuminate\Support\ProcessUtils::escapeArgument(
            self::$artisanBinary,
        );
    }

    // The command as a full Artisan subprocess command line.
    public static function formatCommandString(string $string): string {
        return Str\format(
            '%s %s %s',
            self::phpBinary(),
            self::artisanBinary(),
            $string,
        );
    }

    // Registered command names and their usage lines.
    public function all(): dict<string, string> {
        return $this->usages;
    }

    public function has(string $name): bool {
        return C\contains_key($this->handlers, $name);
    }

    public function events(): Dispatcher<CommandEvent> {
        return $this->events;
    }

    // The registry the commands' signal handlers are registered with, as
    // Symfony's Application::getSignalRegistry() gives it.
    public function getSignalRegistry(): \HackCompat\Console\SignalRegistry {
        $registry =
            $this->signalRegistry ?? new \HackCompat\Console\SignalRegistry();
        $this->signalRegistry = $registry;
        return $registry;
    }

    // Records a command's description.
    public function describe(string $name, string $description): void {
        $this->descriptions[$name] = $description;
    }

    // A command's description, '' when it has none.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function description(string $name): string {
        return $this->descriptions[$name] ?? '';
    }

    // Leaves a registered command out of the command list.
    public function hide(string $name): void {
        $this->hiddenCommands[] = $name;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isHidden(string $name): bool {
        return C\contains_key($this->hiddenCommands, $name);
    }

    public function withTicks(\Hacklar\Ticks $ticks): this {
        $this->ticks = $ticks;
        return $this;
    }

    public function longRunning(
        string $usage,
        int $required,
        int $maximum,
        (function(
            vec<string>,
            \Illuminate\Console\OutputStyle,
            \Hacklar\TickScope,
        ): Awaitable<void>) $run,
    ): void {
        $name = Str\split($usage, ' ')[0];
        $this->interactive($usage, $required, $maximum, ($args, $io) ==> {
            $ticks = $this->ticks;
            invariant($ticks is nonnull, 'No ticks registry configured');
            return $ticks->run(
                \Hacklar\TickHost::command($name),
                $scope ==> $run($args, $io->withScope($scope), $scope),
            );
        });
    }

    public function command(
        string $usage,
        int $required,
        int $maximum,
        (function(vec<string>): Awaitable<void>) $run,
    ): void {
        $this->interactive(
            $usage,
            $required,
            $maximum,
            ($args, $_io) ==> $run($args),
        );
    }
    public function interactive(
        string $usage,
        int $required,
        int $maximum,
        (function(
            vec<string>,
            \Illuminate\Console\OutputStyle,
        ): Awaitable<void>) $run,
    ): void {
        $name = Str\split($usage, ' ')[0];
        invariant(
            $required >= 0 && $required <= $maximum,
            'Invalid argument counts',
        );
        invariant(
            $name !== '' &&
                $name !== 'help' &&
                $name !== 'list' &&
                !C\contains_key($this->handlers, $name),
            'Invalid or duplicate command',
        );
        $this->handlers[$name] = $run;
        $class = $this->registering;
        if ($class is nonnull && !C\contains_key($this->commandClasses, $class))
            $this->commandClasses[$class] = $name;
        $this->usages[$name] = $usage;
        $this->limits[$name] = tuple($required, $maximum);
    }

    public function options(
        string $usage,
        int $required,
        int $maximum,
        dict<string, \Hacklar\OptionType> $options,
        (function(\Illuminate\Console\CommandInput): Awaitable<void>) $run,
    ): void {
        $this->optionCommands[] = Str\split($usage, ' ')[0];
        $this->interactive($usage, 0, \PHP_INT_MAX, async ($tokens, $io) ==> {
            $input =
                \Illuminate\Console\CommandInput::parse($tokens, $options, $io);
            $count = C\count($input->arguments);
            if ($count < $required || $count > $maximum)
                throw
                    new \Hacklar\CommandUsageError('Wrong number of arguments');
            await $run($input);
        });
    }

    public function loadCommandRoute(
        CommandRouteLoader $loader,
        Container $services,
    ): void {
        $previous = clone $this;
        try {
            $loader($this, $services);
        } catch (\Throwable $failure) {
            $this->handlers = $previous->handlers;
            $this->optionCommands = $previous->optionCommands;
            $this->usages = $previous->usages;
            $this->limits = $previous->limits;
            $this->ticks = $previous->ticks;
            throw $failure;
        }
    }

    public async function run(
        vec<string> $arguments,
        ?\Illuminate\Console\OutputStyle $capture = null,
    ): Awaitable<int> {
        $input = $arguments;
        $tokens = vec[];
        $verbosity = 0;
        $unattended = false;
        $literal = false;
        foreach ($arguments as $token) {
            if ($token === '--') $literal = true;
            if (!$literal) {
                if ($token === '-n' || $token === '--no-interaction') {
                    $unattended = true;
                    continue;
                }
                if ($token === '-q' || $token === '--quiet') {
                    $verbosity = -1;
                    continue;
                }
                if (
                    C\contains(keyset['-v', '-vv', '-vvv', '--verbose'], $token)
                ) {
                    if ($verbosity >= 0)
                        $verbosity = \HH\Lib\Math\minva(
                            3,
                            $verbosity +
                                (
                                    $token === '--verbose'
                                        ? 1
                                        : Str\length($token) - 1
                                ),
                        );
                    continue;
                }
                if ($token === '-h') $token = '--help';
            }
            $tokens[] = $token;
        }
        $arguments = $tokens;
        if (C\count($arguments) > 0)
            $arguments[0] = $this->commandName($arguments[0]);
        if (!$this->started) {
            $this->started = true;
            await $this->startingEvents
                ->dispatch(new Events\ArtisanStarting($this));
        }
        $io = $capture;
        if ($io is null) {
            $this->io ??= \Illuminate\Console\OutputStyle::terminal();
            $io = $this->io;
        }
        $io = $io->settings($unattended, $verbosity);
        $name = $arguments[0] ?? 'help';
        if ($name === 'list' || $name === '--help') $name = 'help';
        $subject = $name === 'help'
            ? ($arguments[1] ?? null)
            : (($arguments[1] ?? null) === '--help' ? $name : null);
        if ($subject is nonnull) {
            $usage = $this->usages[$subject] ?? null;
            if ($usage is null) {
                await $io->error('Unknown command '.$subject);
                return 2;
            }
            await $io->line('Usage: '.$usage);
            return 0;
        }
        $handler = $this->handlers[$name] ?? null;
        if ($handler is null) {
            await $io->line(Str\join(
                \HH\Lib\Dict\filter_keys(
                    $this->usages,
                    $command ==>
                        !C\contains_key($this->hiddenCommands, $command),
                ),
                "\n",
            ));
            return $name === 'help' ? 0 : 2;
        }
        $args = Vec\drop($arguments, 1);
        if (!C\contains_key($this->optionCommands, $name)) {
            foreach ($args as $separator => $arg) {
                if ($arg !== '--') continue;
                $args = Vec\concat(
                    Vec\take($args, $separator),
                    Vec\drop($args, $separator + 1),
                );
                break;
            }
        }
        list($min, $max) = $this->limits[$name];
        // A copy, as withContext changes the logger it is called on.
        $log = $this->logger is null
            ? null
            : (clone $this->logger)->withContext(dict['command' => $name]);
        $status = 0;
        $unhandled = null;
        try {
            $status = await AfterResponseContext::withCallbacks(
                $io->deferred(),
                $failure ==> {
                    $message = 'After-response dispatch failed';
                    $exception = \get_class($failure);
                    if ($log is null) \error_log($message.': '.$exception);
                    else
                        $log->log(
                            \Hacklar\LogLevel::ERROR,
                            $message,
                            dict['exception' => $exception],
                        );
                },
                async () ==> {
                    await $this->events
                        ->dispatch(new CommandStarting($name, $input, $io));
                    if (C\count($args) < $min || C\count($args) > $max) {
                        await $io->error('Usage: '.$this->usages[$name]);
                        return 2;
                    }
                    await $handler($args, $io);
                    $log?->log(\Hacklar\LogLevel::INFO, 'Command completed');
                    return 0;
                },
            );
        } catch (\Hacklar\ConsolePromptCancelled $_) {
            $status = 130;
        } catch (\Hacklar\CommandUsageError $usage) {
            $status = 2;
            await $io->error(
                $usage->getMessage()."\nUsage: ".$this->usages[$name],
            );
        } catch (\Hacklar\CommandFailed $failure) {
            $code = $failure->getCode();
            $status = $code !== 0 ? $code : 1;
            $log?->log(\Hacklar\LogLevel::ERROR, 'Command failed');
            // Without a message it is a handler's failure status (Laravel's
            // return self::FAILURE), and the command wrote its own error.
            if ($failure->getMessage() !== '')
                await $io->error($failure->getMessage());
        } catch (ManuallyFailedException $failure) {
            $status = 1;
            $log?->log(\Hacklar\LogLevel::ERROR, 'Command failed');
            await $io->error($failure->getMessage());
        } catch (\Throwable $failure) {
            $code = $failure->getCode();
            $status = $code is int && $code !== 0 ? $code : 1;
            $log?->log(
                \Hacklar\LogLevel::ERROR,
                'Command failed',
                dict['exception' => \get_class($failure)],
            );
            $unhandled = $failure;
        } finally {
            await $io->deferred()->run();
            await $this->events
                ->dispatch(new CommandFinished($name, $input, $io, $status));
        }
        if ($unhandled is nonnull) throw $unhandled;
        return $status;
    }
}
