namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{IO, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\OutputStyle;
use type Illuminate\Contracts\Console\Kernel as KernelContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Bootstrap\{BootProviders, RegisterProviders};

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

    public function __construct(
        private (function(): Artisan) $createArtisan,
        private ?(function(vec<string>, int): Awaitable<void>) $terminator =
            null,
        private ?Application $app = null,
    ) {}

    public function bootstrap(): void {
        if ($this->bootstrapping) return;
        $this->bootstrapping = true;
        try {
            $app = $this->app;
            if (
                $app is nonnull &&
                (!$app->hasBeenBootstrapped() || !$app->isBooted())
            ) {
                $app->bootstrapWith(
                    vec[RegisterProviders::class, BootProviders::class],
                );
            }

            $this->artisan ??= ($this->createArtisan)();
            $artisan = $this->artisan;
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
        $this->commandStartedAt = new \DateTimeImmutable();
        $this->commandStartedNs = \clock_gettime_ns(\CLOCK_MONOTONIC);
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
        $elapsed = (
            \clock_gettime_ns(\CLOCK_MONOTONIC) - $this->commandStartedNs
        ) /
            1000000;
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

    public function getArtisan(): Artisan {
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
        (function(vec<string>): Awaitable<void>) $callback,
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
}
