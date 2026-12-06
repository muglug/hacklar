namespace Illuminate\Foundation\Console;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Console\OutputStyle;
use type Illuminate\Contracts\Console\Kernel as KernelContract;

final class Kernel implements KernelContract {
    private ?Artisan $artisan = null;

    public function __construct(
        private (function(): Artisan) $createArtisan,
        private ?(function(vec<string>, int): Awaitable<void>) $terminator =
            null,
    ) {}

    public function bootstrap(): void {
        $this->artisan ??= ($this->createArtisan)();
    }

    public function handle(
        vec<string> $input,
        ?OutputStyle $output = null,
    ): Awaitable<int> {
        $this->bootstrap();
        return ($this->artisan as nonnull)->run($input, $output);
    }

    public async function terminate(
        vec<string> $input,
        int $status,
    ): Awaitable<void> {
        $terminator = $this->terminator;
        if ($terminator is nonnull) await $terminator($input, $status);
    }
}
