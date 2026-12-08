namespace Illuminate\Console;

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
 * attribute, plus getArguments() and getOptions() when it uses the
 * HasParameters trait (the generators keep their typed getOptions()). The Description, Help,
 * Hidden, Aliases and Usage attributes are read there too, as Laravel's
 * constructor reads them. Option shortcuts and argument and option
 * defaults are parsed but not applied, as the console application takes
 * long options only and leaves missing values null.
 */
abstract class Command {
    use Concerns\CallsCommands;
    use Concerns\ConfiguresPrompts;
    use Concerns\InteractsWithIO;
    use Concerns\InteractsWithSignals;
    use Concerns\PromptsForMissingInput;

    private bool $hidden = false;
    private ?Application $application = null;

    // The name and signature of the console command.
    protected ?string $signature = null;

    // The console command description.
    protected string $description = '';

    // The console command help text.
    protected string $help = '';

    // The console command name aliases.
    protected vec<string> $aliases = vec[];

    // The console command's example usages.
    protected vec<string> $usages = vec[];

    private bool $configuredFromAttributes = false;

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
        $this->usages[] = $usage;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getUsages(): vec<string> {
        return $this->usages;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getDescription(): string {
        $this->configureFromAttributes();
        return $this->description;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getHelp(): string {
        $this->configureFromAttributes();
        return $this->help;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAliases(): vec<string> {
        $this->configureFromAttributes();
        return $this->aliases;
    }

    // The command's name, arguments and options, from its signature and
    // getArguments()/getOptions().
    public function getDefinition(): (
        string,
        vec<\HackCompat\Console\InputArgument>,
        vec<\HackCompat\Console\InputOption>,
    ) {
        $this->configureFromAttributes();
        $signature = $this->signature;
        if ($signature is null)
            throw new \LogicException(
                'The command defined in "'.nameof static.'" has no signature.',
            );
        list($name, $arguments, $options) = Parser::parse($signature);
        // The HasParameters trait supplies getArguments() and getOptions().
        list($moreArguments, $moreOptions) = $this->specifyParameters();
        return tuple(
            $name,
            \HH\Lib\Vec\concat($arguments, $moreArguments),
            \HH\Lib\Vec\concat($options, $moreOptions),
        );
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
        $run = async (CommandInput $input) ==> {
            $this->setInput($input);
            await $this->interact($input);
            await $handle($input);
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

    // The command's name: its signature's name, else its class name.
    public function getName(): string {
        $this->configureFromAttributes();
        $signature = $this->signature;
        return
            $signature is null ? nameof static : Parser::parse($signature)[0];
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
    protected function specifyParameters(): (
        vec<\HackCompat\Console\InputArgument>,
        vec<\HackCompat\Console\InputOption>,
    ) {
        return tuple(vec[], vec[]);
    }

    <<__Override>>
    protected function signalRegistry(): \HackCompat\Console\SignalRegistry {
        return ($this->application ?? new Application())->getSignalRegistry();
    }

    public function isHidden(): bool {
        $this->configureFromAttributes();
        return $this->hidden;
    }

    public function setHidden(bool $hidden = true): this {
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
