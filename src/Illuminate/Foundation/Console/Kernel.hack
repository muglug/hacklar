namespace Illuminate\Foundation\Console;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\OutputStyle;
use type Illuminate\Contracts\Console\Kernel as KernelContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Bootstrap\{BootProviders, RegisterProviders};

final class Kernel implements KernelContract {
    private ?Artisan $artisan = null;
    private bool $bootstrapping = false;
    private int $nextCommandRoute = 0;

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
}
