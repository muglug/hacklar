namespace Illuminate\Database;

use namespace HH\Lib\{C, Str, Vec};

case type SeederClasses = Seeder | vec<Seeder>;

/**
 * Laravel's seeder base. Laravel resolves seeder class names through the
 * container and calls run() with injected parameters; here call() takes
 * seeder instances, and run() receives the seeding transaction, as models
 * write through an executor rather than a default connection. callOnce()
 * remembers seeders by class. A seeder using WithoutModelEvents runs with
 * model events muted.
 */
abstract class Seeder {
    protected ?\Illuminate\Console\Command $command = null;
    protected ?\Illuminate\Contracts\Container\Container $container = null;
    protected static keyset<string> $called = keyset[];

    abstract public function run(\Hacklar\Transaction $tx): Awaitable<void>;

    // Runs the seeders in the current seeding transaction, reporting each
    // to the command's output unless silent.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function call(
        SeederClasses $class,
        bool $silent = false,
        dict<string, mixed> $parameters = dict[],
    ): Awaitable<this> {
        $tx = $this->transaction;
        invariant($tx is nonnull, 'Seeders call others while seeding');
        foreach ($class is Seeder ? vec[$class] : $class as $seeder) {
            $seeder = $this->resolve($seeder);
            $name = \get_class($seeder);
            $output = $silent ? null : $this->command?->getOutput();
            if ($output is nonnull)
                await \HackCompat\Console\Components::twoColumnDetail(
                    $output,
                    $name,
                    'RUNNING',
                );
            $startTime = (float)\microtime(true);
            await $seeder->invoke($tx, $parameters);
            if ($output is nonnull) {
                $runTime = Str\format_number(
                    ((float)\microtime(true) - $startTime) * 1000.0,
                );
                await \HackCompat\Console\Components::twoColumnDetail(
                    $output,
                    $name,
                    $runTime.' ms DONE',
                );
                await $output->writeln('');
            }
            static::$called[] = $name;
        }
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function callWith(
        SeederClasses $class,
        dict<string, mixed> $parameters = dict[],
    ): Awaitable<void> {
        await $this->call($class, false, $parameters);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function callSilent(
        SeederClasses $class,
        dict<string, mixed> $parameters = dict[],
    ): Awaitable<void> {
        await $this->call($class, true, $parameters);
    }

    // Calls the seeders whose classes have not been called yet.
    public async function callOnce(
        SeederClasses $class,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $silent = false,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $parameters = dict[],
    ): Awaitable<void> {
        foreach ($class is Seeder ? vec[$class] : $class as $seeder) {
            if (C\contains_key(static::$called, \get_class($seeder))) continue;
            await $this->call($seeder, $silent, $parameters);
        }
    }

    // Laravel builds the seeder from its class; here the instance is given
    // and receives this seeder's container and command.
    protected function resolve(Seeder $seeder): Seeder {
        $container = $this->container;
        if ($container is nonnull) $seeder->setContainer($container);
        $command = $this->command;
        if ($command is nonnull) $seeder->setCommand($command);
        return $seeder;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setContainer(
        \Illuminate\Contracts\Container\Container $container,
    ): this {
        $this->container = $container;
        return $this;
    }

    public function setCommand(\Illuminate\Console\Command $command): this {
        $this->command = $command;
        return $this;
    }

    private ?\Hacklar\Transaction $transaction = null;

    // Laravel's __invoke(): runs the seeder in $tx. Parameters, which
    // Laravel passes to run(), are not used by typed run() methods.
    public async function invoke(
        \Hacklar\Transaction $tx,
        dict<string, mixed> $_parameters = dict[],
    ): Awaitable<void> {
        $previous = $this->transaction;
        $this->transaction = $tx;
        try {
            if ($this->withoutModelEventsWhileSeeding()) {
                await \Illuminate\Database\Eloquent\Model::withoutEvents(
                    () ==> $this->run($tx),
                );
            } else {
                await $this->run($tx);
            }
        } finally {
            $this->transaction = $previous;
        }
    }

    // Whether the seeder uses WithoutModelEvents, which Laravel detects by
    // its traits; the trait overrides this.
    protected function withoutModelEventsWhileSeeding(): bool {
        return false;
    }

    // The classes called so far, for tests.
    public static function called(): vec<string> {
        return vec(static::$called);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function flushCalled(): void {
        static::$called = keyset[];
    }
}
