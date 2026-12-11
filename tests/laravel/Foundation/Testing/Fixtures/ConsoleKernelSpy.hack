namespace Hacklar\Test\Laravel\Foundation\Testing\Fixtures;

use type Illuminate\Console\OutputStyle;

// Port of tests/Foundation/Testing/Fixtures/ConsoleKernelSpy.php: records
// the commands called through the console kernel.
final class ConsoleKernelSpy implements \Illuminate\Contracts\Console\Kernel {
    public vec<(string, vec<string>)> $calls = vec[];

    public function bootstrap(): void {}

    public async function handle(
        vec<string> $_input,
        ?OutputStyle $_output = null,
    ): Awaitable<int> {
        return 0;
    }

    public async function call(
        string $command,
        vec<string> $parameters = vec[],
        ?OutputStyle $_outputBuffer = null,
    ): Awaitable<int> {
        $this->calls[] = tuple($command, $parameters);
        return 0;
    }

    public async function queue(
        string $_command,
        vec<string> $_parameters = vec[],
    ): Awaitable<string> {
        return '';
    }

    public function all(): dict<string, string> {
        return dict[];
    }

    public function output(): string {
        return '';
    }

    public async function terminate(
        vec<string> $_input,
        int $_status,
    ): Awaitable<void> {}
}
