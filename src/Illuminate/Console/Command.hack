namespace Illuminate\Console;

use namespace HH\Lib\Str;
use type HackCompat\Console\{InputArgument, InputOption};
use type Illuminate\Contracts\Console\Isolatable;

/**
 * Laravel's console command base. Commands here register a typed handler
 * with the console application; this base holds the input and output of
 * the current run and offers Laravel's helpers over them. Arguments are
 * positional, so argument() takes an index. A command remembers the
 * console application it registered with (setApplication()), which
 * call() and callSilently() run other commands through.
 *
 * A command can register from a Laravel signature with
 * registerSignature(): the $signature property or the Signature
 * attribute, or the $name property plus getArguments() and getOptions()
 * when it uses the HasParameters trait (the generators keep their typed
 * getOptions(), so HasParameters is not on this base). The Description,
 * Help, Hidden, Aliases and Usage attributes are read there too, as
 * Laravel's constructor reads them. Option shortcuts and argument and
 * option defaults are parsed but not applied, as the console application
 * takes long options only and leaves missing values null.
 *
 * Hack differences in the run lifecycle:
 * - There is no base constructor: Laravel's configures the command, but
 *   Hack makes every subclass constructor call parent::__construct() once
 *   the base declares one, and commands declare constructors for their
 *   dependencies. The same configuration runs once on first use instead
 *   (configureCommand()).
 * - run() takes the CommandInput, which carries the command's output,
 *   where Laravel takes Symfony's input and output. execute() runs the
 *   handler set with setCode() (registerSignature() sets it), where
 *   Laravel calls handle() or __invoke() through the container. The
 *   handler's exit status is 0 unless it fails.
 * - An Isolatable command's --isolated is a flag: the isolated exit code
 *   comes from $isolatedExitCode, where Laravel also reads --isolated=N.
 * - getLaravel() and setLaravel() take the application contract; the
 *   container's application is used when none was set.
 */
abstract class Command {
    use Concerns\CallsCommands;
    use Concerns\ConfiguresPrompts;
    use Concerns\InteractsWithIO;
    use Concerns\InteractsWithSignals;
    use Concerns\PromptsForMissingInput;

    // The Laravel application instance; several commands declare their
    // own $laravel property, so the base keeps it under its own name.
    private ?\Illuminate\Contracts\Foundation\Application $laravelApplication =
        null;

    // Indicates whether the command should be shown in the Artisan command
    // list.
    protected bool $hidden = false;
    private ?Application $application = null;

    // The name and signature of the console command.
    protected ?string $signature = null;

    // The console command name.
    protected ?string $name = null;

    // The console command description.
    protected string $description = '';

    // The console command help text.
    protected string $help = '';

    // Indicates whether only one instance of the command can run at any
    // given time.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    protected bool $isolated = false;

    // The default exit code for isolated commands.
    protected int $isolatedExitCode = 0;

    // The console command name aliases.
    protected vec<string> $aliases = vec[];

    // The console command's example usages.
    protected vec<string> $usages = vec[];

    // The command's name, arguments and options once configured.
    private ?(string, vec<InputArgument>, vec<InputOption>) $definition = null;

    // Hack-only: the handler execute() runs, Symfony's setCode().
    private ?(function(CommandInput): Awaitable<void>) $code = null;

    private bool $configured = false;
    private bool $configuredFromAttributes = false;

    /**
     * Hack-only: the body of Laravel's constructor, run once. It reads the
     * attributes, builds the definition from the signature (or the name and
     * getArguments()/getOptions()), applies configureDefaults() and adds
     * --isolated to an Isolatable command.
     */
    private function configureCommand(): void {
        if ($this->configured) return;
        $this->configured = true;
        $this->configureFromAttributes();

        if ($this->signature is nonnull) {
            $this->configureUsingFluentDefinition();
        } else {
            $name = $this->name;
            if ($name is nonnull) {
                list($arguments, $options) = $this->specifyParameters();
                $this->definition = tuple($name, $arguments, $options);
            }
        }

        $this->configureDefaults();

        if ($this is Isolatable) {
            $this->configureIsolation();
        }
    }

    /**
     * Configure argument/option defaults that can't be expressed as static
     * signature text, by patching the already-built definition.
     */
    protected function configureDefaults(): void {
        //
    }

    // Configure the console command from the attributes on the class.
    protected function configureFromAttributes(): void {
        if ($this->configuredFromAttributes) return;
        $this->configuredFromAttributes = true;
        $reflection = new \ReflectionClass(static::class);

        $signature =
            $reflection->getAttributeClass(Attributes\Signature::class);
        if ($signature is nonnull) {
            $this->signature = $signature->signature;
            $aliases = $signature->aliases;
            if ($aliases is nonnull) $this->aliases = $aliases;
        }

        $description =
            $reflection->getAttributeClass(Attributes\Description::class);
        if ($description is nonnull)
            $this->description = $description->description;

        $help = $reflection->getAttributeClass(Attributes\Help::class);
        if ($help is nonnull) $this->help = $help->help;

        if ($reflection->getAttributeClass(Attributes\Hidden::class) is nonnull)
            $this->hidden = true;

        $aliases = $reflection->getAttributeClass(Attributes\Aliases::class);
        if ($aliases is nonnull) $this->aliases = $aliases->aliases;

        $this->configureUsageFromAttribute();
    }

    // Configure the console command using a fluent definition.
    protected function configureUsingFluentDefinition(): void {
        $signature = $this->signature;
        invariant($signature is nonnull, 'The command has no signature.');
        list($name, $arguments, $options) = Parser::parse($signature);
        $this->name = $name;
        $this->definition = tuple($name, $arguments, $options);
    }

    // Configure the console command for isolation.
    protected function configureIsolation(): void {
        $definition = $this->definition;
        if ($definition is null) return;
        list($name, $arguments, $options) = $definition;
        $options[] = new InputOption(
            'isolated',
            null,
            InputOption::VALUE_NONE,
            'Do not run the command if another instance of the command is already running',
        );
        $this->definition = tuple($name, $arguments, $options);
    }

    // Run the console command: Symfony's run() sets the input, asks for
    // missing input and executes; the exit status is returned. The output
    // defaults to the input's.
    public async function run(
        \Illuminate\Console\CommandInput $input,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?\Illuminate\Console\OutputStyle $output = null,
    ): Awaitable<int> {
        $this->setInput($input);

        $this->configurePrompts($input);

        if ($output is nonnull) $this->setOutput($output);

        try {
            await $this->interact($input);
            return await $this->execute($input, $this->getOutput());
        } finally {
            $this->untrap();
        }
    }

    // Execute the console command.
    protected async function execute(
        \Illuminate\Console\CommandInput $input,
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        \Illuminate\Console\OutputStyle $output,
    ): Awaitable<int> {
        $isolated = $this is Isolatable &&
            ($this->isolated || $input->flag('isolated'));
        $locked = false;
        if ($isolated) {
            $created = await $this->commandIsolationMutex()->create($this);
            $locked = !$created;
        }
        if ($locked) {
            await $this->comment(Str\format(
                'The [%s] command is already running.',
                $this->getName(),
            ));

            return $this->isolatedExitCode;
        }

        $code = $this->code;
        try {
            if ($code is null)
                throw new \LogicException(
                    'The command defined in "'.
                    nameof static.
                    '" has no handler.',
                );
            await $code($input);
            $status = 0;
        } catch (ManuallyFailedException $e) {
            await $this->components->error($e->getMessage());

            $status = 1;
        } catch (\Throwable $e) {
            if ($isolated) await $this->commandIsolationMutex()->forget($this);
            throw $e;
        }
        if ($isolated) await $this->commandIsolationMutex()->forget($this);
        return $status;
    }

    // Hack-only: set the handler execute() runs, as Symfony's setCode().
    /* HAKANA_IGNORE[UnusedReturnValue] Symfony API. */
    public function setCode(
        (function(CommandInput): Awaitable<void>) $code,
    ): this {
        $this->code = $code;
        return $this;
    }

    // Get a command isolation mutex instance for the command.
    protected function commandIsolationMutex(
    ): \Illuminate\Console\CommandMutex {
        $laravel = $this->getLaravel();
        return $laravel->bound<CommandMutex>()
            ? $laravel->get<CommandMutex>()
            : new CacheCommandMutex(
                $laravel->get<\Illuminate\Contracts\Cache\Factory>(),
            );
    }

    // Configure the console command's usages from the Usage attribute.
    protected function configureUsageFromAttribute(): void {
        $usage = (new \ReflectionClass(static::class))
            ->getAttributeClass(Attributes\Usage::class);
        if ($usage is nonnull)
            foreach ($usage->usages as $one)
                $this->addUsage($one);
    }

    // Add a command usage example.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function addUsage(string $usage): this {
        $this->configureCommand();
        $this->usages[] = $usage;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getUsages(): vec<string> {
        $this->configureCommand();
        return $this->usages;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDescription(): string {
        $this->configureCommand();
        return $this->description;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getHelp(): string {
        $this->configureCommand();
        return $this->help;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAliases(): vec<string> {
        $this->configureCommand();
        return $this->aliases;
    }

    // The command's name, arguments and options, from its signature, or
    // its name and getArguments()/getOptions().
    public function getDefinition(
    ): (string, vec<InputArgument>, vec<InputOption>) {
        $this->configureCommand();
        $definition = $this->definition;
        if ($definition is null)
            throw new \LogicException(
                'The command defined in "'.nameof static.'" has no signature.',
            );
        return $definition;
    }

    // Hack-only: register the command's handler under its signature's
    // name and aliases, with the argument counts and options it declares.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function registerSignature(
        Application $artisan,
        (function(CommandInput): Awaitable<void>) $handle,
    ): void {
        $this->setApplication($artisan);
        list($name, $arguments, $options) = $this->getDefinition();

        $required = 0;
        $maximum = 0;
        $usage = '';
        foreach ($arguments as $argument) {
            $label = \HH\Lib\Str\uppercase($argument->getName());
            if ($argument->isArray()) {
                $maximum = \PHP_INT_MAX;
                if ($argument->isRequired()) $required++;
                $label .= '...';
            } else if ($maximum !== \PHP_INT_MAX) {
                $maximum++;
            }
            if ($argument->isRequired() && !$argument->isArray()) $required++;
            $usage .= ' '.($argument->isRequired() ? $label : '['.$label.']');
        }
        $spec = dict[];
        foreach ($options as $option) {
            $spec[$option->getName()] = $option->acceptValue()
                ? \Hacklar\OptionType::VALUE
                : \Hacklar\OptionType::FLAG;
            $usage .= ' [--'.
                $option->getName().
                (
                    $option->acceptValue()
                        ? '='.\HH\Lib\Str\uppercase($option->getName())
                        : ''
                ).
                ']';
        }

        // A command that prompts for missing arguments takes them as
        // optional, and fails on them in interact() when it cannot ask.
        if ($this is \Illuminate\Contracts\Console\PromptsForMissingInput)
            $required = 0;
        $this->setCode($handle);
        $run = async (CommandInput $input) ==> {
            $status = await $this->run($input);
            // A failure status without a message, as a handler's return
            // self::FAILURE; the command wrote its own error.
            if ($status !== 0) throw new \Hacklar\CommandFailed('', $status);
        };

        foreach (\HH\Lib\Vec\concat(vec[$name], $this->aliases) as $command) {
            $artisan->options(
                $command.$usage,
                $required,
                $maximum,
                $spec,
                $run,
            );
            if ($this->description !== '')
                $artisan->describe($command, $this->description);
            if ($this->hidden) $artisan->hide($command);
        }
    }

    // Hack-only: registers the command's handler with the application,
    // which Application::addCommand() calls.
    abstract public function register(Application $artisan): void;

    // The command's name: its signature's name or $name, else its class
    // name.
    public function getName(): string {
        $this->configureCommand();
        return $this->name ?? nameof static;
    }

    // The isolation lock's identifier, null for one lock per command.
    public function isolatableId(): ?string {
        return null;
    }

    // Seconds the isolation lock is held for.
    public function isolationLockExpiresAt(): int {
        return 3600;
    }

    // The arguments and options declared besides the signature; the
    // HasParameters trait replaces this with getArguments() and
    // getOptions().
    protected function specifyParameters(
    ): (vec<InputArgument>, vec<InputOption>) {
        return tuple(vec[], vec[]);
    }

    <<__Override>>
    protected function signalRegistry(): \HackCompat\Console\SignalRegistry {
        return ($this->application ?? new Application())->getSignalRegistry();
    }

    public function isHidden(): bool {
        $this->configureCommand();
        return $this->hidden;
    }

    public function setHidden(bool $hidden = true): this {
        $this->configureCommand();
        $this->hidden = $hidden;
        return $this;
    }

    // Stops the command with a failure; the console prints the message.
    public function fail(?string $exception = null): noreturn {
        throw new \Hacklar\CommandFailed(
            $exception ?? 'Command failed manually.',
            1,
        );
    }

    public function setApplication(?Application $application): void {
        $this->application = $application;
    }

    public function getApplication(): ?Application {
        return $this->application;
    }

    // Get the Laravel application instance: the one set, else the
    // container's.
    public function getLaravel(): \Illuminate\Contracts\Foundation\Application {
        return $this->laravelApplication ??
            \Illuminate\Container\Container::getInstance()
                ->get<\Illuminate\Contracts\Foundation\Application>();
    }

    // Set the Laravel application instance.
    public function setLaravel(
        \Illuminate\Contracts\Foundation\Application $laravel,
    ): void {
        $this->laravelApplication = $laravel;
    }

    // The console application that runs a command called by name.
    <<__Override>>
    protected function resolveCommand(string $command): Application {
        $application = $this->application;
        if ($application is null || !$application->has($command))
            throw new \Hacklar\CommandFailed(
                'The command "'.$command.'" does not exist.',
                1,
            );
        return $application;
    }
}
