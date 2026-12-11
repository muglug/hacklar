namespace Hacklar\Test\Laravel\Foundation\Testing\Fixtures;

use type Illuminate\Console\OutputStyle;
use type Illuminate\Database\Connection;

// The LazilyRefreshDatabase tests' anonymous ConsoleKernelSpy subclass:
// runs "select 2" on the connection before recording each call, as a
// migration would query it.
final class QueryingConsoleKernelSpy
    implements \Illuminate\Contracts\Console\Kernel {
    public vec<(string, vec<string>)> $calls = vec[];

    public function __construct(private Connection $database) {}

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
        await $this->database->select(\Hacklar\Sql::raw('select 2'));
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
