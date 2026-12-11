namespace Illuminate\Contracts\Console;

use type Illuminate\Console\OutputStyle;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve the Laravel console kernel contract. */
interface Kernel {
    public function bootstrap(): void;

    public function handle(
        vec<string> $input,
        ?OutputStyle $output = null,
    ): Awaitable<int>;

    public function call(
        string $command,
        vec<string> $parameters = vec[],
        ?OutputStyle $outputBuffer = null,
    ): Awaitable<int>;

    // Queue the given console command; resolves to the delivery ID.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function queue(
        string $command,
        vec<string> $parameters = vec[],
    ): Awaitable<string>;

    public function all(): dict<string, string>;

    public function output(): string;

    public function terminate(vec<string> $input, int $status): Awaitable<void>;
}
