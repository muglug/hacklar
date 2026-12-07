namespace Illuminate\Foundation\Console;

use namespace HH\Lib\{IO, Vec};
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\OutputStyle;
use type Illuminate\Contracts\Console\Kernel as KernelContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Bootstrap\{BootProviders, RegisterProviders};

final class Kernel implements KernelContract {
    use \Illuminate\Support\InteractsWithTime;
    private ?Artisan $artisan = null;
    private bool $bootstrapping = false;
    private int $nextCommandRoute = 0;
    private ?IO\MemoryHandle $lastOutput = null;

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
        if ($terminator is null) return;
        $app = $this->app;
        await (
            $app is null
                ? $terminator($input, $status)
                : $app->runWithModelEvents(() ==> $terminator($input, $status))
        );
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
    public function command(
        string $signature,
        (function(vec<string>): Awaitable<void>) $callback,
    ): void {
        $this->getArtisan()->command($signature, 0, \PHP_INT_MAX, $callback);
    }
}
