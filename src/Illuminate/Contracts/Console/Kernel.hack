namespace Illuminate\Contracts\Console;

use type Illuminate\Console\OutputStyle;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel console kernel contract. */
interface Kernel {
    public function bootstrap(): void;

    public function handle(
        vec<string> $input,
        ?OutputStyle $output = null,
    ): Awaitable<int>;

    public function terminate(vec<string> $input, int $status): Awaitable<void>;
}
