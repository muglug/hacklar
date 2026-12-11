namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{IO, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\OutputStyle;
use type Illuminate\Contracts\Console\Kernel as KernelContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Bootstrap\{
    BootProviders,
    RegisterFacades,
    RegisterProviders,
};

type CommandLifecycleHandler = (function(
    \DateTimeImmutable,
    vec<string>,
    int,
): void);

final class Kernel implements KernelContract {
    use \Illuminate\Support\InteractsWithTime;
    private ?Artisan $artisan = null;
    private bool $bootstrapping = false;
    private int $nextCommandRoute = 0;
    private ?IO\MemoryHandle $lastOutput = null;
    protected ?\DateTimeImmutable $commandStartedAt = null;
    private int $commandStartedNs = 0;
    private vec<shape(
        'threshold' => num,
        'handler' => CommandLifecycleHandler,
    )> $commandLifecycleDurationHandlers = vec[];
    // Commands added with addCommands(), registered when Artisan is built.
    private vec<\Illuminate\Console\Command> $commands = vec[];
    private bool $commandsLoaded = false;

    public function __construct(
        private (function(): Artisan) $createArtisan,
        private ?(function(vec<string>, int): Awaitable<void>) $terminator =
            null,
        private ?Application $app = null,
        // Times command lifecycles, as Laravel's Carbon::now() does, so
        // tests can freeze it; else the application's bound clock, else
        // the monotonic system clock.
        private ?\Hacklar\Clock $clock = null,
    ) {}

    private function lifecycleClock(): ?\Hacklar\Clock {
        $clock = $this->clock;
        if ($clock is nonnull) return $clock;
        $app = $this->app;
        return $app is nonnull && $app->bound<\Hacklar\Clock>()
            ? $app->get<\Hacklar\Clock>()
            : null;
    }

    public function bootstrap(): void {
        if ($this->bootstrapping) return;
        $this->bootstrapping = true;
        try {
            $app = $this->app;
            if (
                $app is nonnull &&
                (!$app->hasBeenBootstrapped() || !$app->isBooted())
            ) {
                $app->bootstrapWith($this->bootstrappers());
            }

            $this->artisan ??= ($this->createArtisan)();
            $artisan = $this->artisan;
            if (!$this->commandsLoaded) {
                $this->commandsLoaded = true;
                $this->commands();
                foreach ($this->commands as $command)
                    $artisan->addCommand($command);
            }
            if ($app is nonnull) {
                while (
                    $app->loadNextCommandRoute(
                        $artisan,
                        $this->nextCommandRoute,
                    )
                )
                    $this->nextCommandRoute++;
            }
        } finally {
            $this->bootstrapping = false;
        }
    }

    public function handle(
        vec<string> $input,
        ?OutputStyle $output = null,
    ): Awaitable<int> {
        $clock = $this->lifecycleClock();
        if ($clock is nonnull) {
            $this->commandStartedAt = $clock->preciseNow();
            $this->commandStartedNs = $clock->microseconds() * 1000;
        } else {
            $this->commandStartedAt = new \DateTimeImmutable();
            $this->commandStartedNs = \clock_gettime_ns(\CLOCK_MONOTONIC);
        }
        $run = () ==> {
            $this->bootstrap();
            return ($this->artisan as nonnull)->run($input, $output);
        };
        $app = $this->app;
        return $app is null ? $run() : $app->runWithModelEvents($run);
    }

    public async function terminate(
        vec<string> $input,
        int $status,
    ): Awaitable<void> {
        $terminator = $this->terminator;
        if ($terminator is nonnull) {
            $app = $this->app;
            await (
                $app is null
                    ? $terminator($input, $status)
                    : $app->runWithModelEvents(
                        () ==> $terminator($input, $status),
                    )
            );
        }
        $started = $this->commandStartedAt;
        if ($started is null) return;
        $clock = $this->lifecycleClock();
        $nowNs = $clock is nonnull
            ? $clock->microseconds() * 1000
            : \clock_gettime_ns(\CLOCK_MONOTONIC);
        $elapsed = ($nowNs - $this->commandStartedNs) / 1000000;
        foreach ($this->commandLifecycleDurationHandlers as $entry) {
            if ($elapsed > $entry['threshold'])
                ($entry['handler'])($started, $input, $status);
        }
        $this->commandStartedAt = null;
    }

    // Calls $handler from terminate() when the command ran longer than
    // $threshold milliseconds.
    public function whenCommandLifecycleIsLongerThan(
        num $threshold,
        CommandLifecycleHandler $handler,
    ): void {
        $this->commandLifecycleDurationHandlers[] =
            shape('threshold' => $threshold, 'handler' => $handler);
    }

    // When the current command started, or null outside handle/terminate.
    public function commandStartedAt(): ?\DateTimeImmutable {
        return $this->commandStartedAt;
    }

    // Runs a command by name and records its output for output().
    public async function call(
        string $command,
        vec<string> $parameters = vec[],
        ?OutputStyle $outputBuffer = null,
    ): Awaitable<int> {
        $buffer = null;
        if ($outputBuffer is null) {
            $buffer = new IO\MemoryHandle();
            $outputBuffer = OutputStyle::scripted(
                new IO\MemoryHandle(),
                $buffer,
                $buffer,
                false,
            );
        }
        $status = await $this->handle(
            Vec\concat(vec[$command], $parameters),
            $outputBuffer,
        );
        $this->lastOutput = $buffer;
        return $status;
    }

    // The output of the last call() that used its own buffer.
    public function output(): string {
        return $this->lastOutput?->getBuffer() ?? '';
    }

    // Registered commands and their usage lines.
    public function all(): dict<string, string> {
        return $this->getArtisan()->all();
    }

    protected function getArtisan(): Artisan {
        $this->bootstrap();
        return $this->artisan as nonnull;
    }

    public function setArtisan(?Artisan $artisan): void {
        $this->artisan = $artisan;
    }

    // Laravel's closure command: any number of arguments.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function command(
        string $signature,
        ClosureCommandCallback $callback,
    ): ClosureCommand {
        $command = new ClosureCommand($signature, $callback);
        $command->register($this->getArtisan());
        return $command;
    }

    // Queue the given console command; resolves to the delivery ID. The
    // worker must register QueuedCommand with its job queue.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function queue(
        string $command,
        vec<string> $parameters = vec[],
    ): Awaitable<string> {
        $app = $this->app;
        invariant($app is nonnull, 'Queueing a command needs the application');
        return $app->make<\Illuminate\Contracts\Bus\QueueingDispatcher>()
            ->dispatchToQueue(
                (new QueuedCommand(Vec\concat(vec[$command], $parameters)))
                    ->toQueuedCommand(),
            );
    }

    // Register the application's commands; Laravel's applications override
    // it to load() command directories.
    protected function commands(): void {}

    // Define the application's command schedule.
    protected function schedule(
        /* HAKANA_IGNORE[UnusedParameter] Laravel API. */
        \Illuminate\Console\Scheduling\Schedule $schedule,
    ): void {}

    // A schedule in the schedule timezone, using the schedule cache store,
    // with the kernel's schedule() events.
    public function resolveConsoleSchedule(
    ): \Illuminate\Console\Scheduling\Schedule {
        $schedule = new \Illuminate\Console\Scheduling\Schedule(
            $this->scheduleTimezone(),
        );
        $this->schedule($schedule->useCache($this->scheduleCache()));
        return $schedule;
    }

    protected function scheduleTimezone(): ?string {
        $timezone = $this->config('app.schedule_timezone') ??
            $this->config('app.timezone');
        return $timezone is string ? $timezone : null;
    }

    protected function scheduleCache(): ?string {
        $store = $this->config('cache.schedule_store');
        if ($store is string) return $store;
        $driver = \getenv('SCHEDULE_CACHE_DRIVER');
        if ($driver is string) return $driver;
        $store = \getenv('SCHEDULE_CACHE_STORE');
        return $store is string ? $store : null;
    }

    private function config(string $key): mixed {
        $app = $this->app;
        if ($app is null || !$app->bound<\Illuminate\Config\Repository>())
            return null;
        return $app->get<\Illuminate\Config\Repository>()->get($key);
    }

    // Add a command to the console application.
    public function registerCommand(
        \Illuminate\Console\Command $command,
    ): void {
        $this->getArtisan()->addCommand($command);
    }

    // Commands to register when the console application is built.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function addCommands(vec<\Illuminate\Console\Command> $commands): this {
        foreach ($commands as $command)
            if (!\HH\Lib\C\contains($this->commands, $command))
                $this->commands[] = $command;
        return $this;
    }

    // The bootstrappers bootstrap() runs.
    protected function bootstrappers(): vec<class<\Hacklar\Bootstrapper>> {
        return vec[
            RegisterFacades::class,
            RegisterProviders::class,
            BootProviders::class,
        ];
    }

    // Bootstrap the application without booting its service providers.
    public function bootstrapWithoutBootingProviders(): void {
        $this->app?->bootstrapWith(Vec\filter(
            $this->bootstrappers(),
            $bootstrapper ==> $bootstrapper !== BootProviders::class,
        ));
    }

    // Write an error to the console through the exception handler.
    /* HAKANA_IGNORE[UnusedPrivateMethod] Laravel API. */
    protected function renderException(
        OutputStyle $output,
        \Throwable $e,
    ): Awaitable<void> {
        $handler = $this->app?->errors ??
            new \Illuminate\Foundation\Exceptions\Handler();
        return $handler->renderForConsole($output, $e);
    }
}
