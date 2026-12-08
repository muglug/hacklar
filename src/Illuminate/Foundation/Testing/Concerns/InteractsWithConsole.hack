namespace Illuminate\Foundation\Testing\Concerns;

use type Illuminate\Contracts\Console\Kernel;
use type Illuminate\Testing\PendingCommand;

/**
 * Laravel's console helpers for tests. artisan() always returns the
 * PendingCommand, whose run() must be awaited; Laravel returns the exit
 * code instead when console output is not mocked, which realArtisan()
 * does here. The expectations live on the PendingCommand rather than on
 * the test case, so withoutMockingConsoleOutput() is not ported.
 */
trait InteractsWithConsole {
    require extends \HackCompat\Testing\TestCase;

    // Provided by InteractsWithTestCaseLifecycle.
    abstract public function app(): \Illuminate\Foundation\Application;

    // Call an Artisan command and return the pending command to assert on.
    public function artisan(
        string $command,
        vec<string> $parameters = vec[],
    ): PendingCommand {
        return $this->mockArtisan($command, $parameters);
    }

    // Create a pending command that captures and checks its output.
    public function mockArtisan(
        string $command,
        vec<string> $parameters = vec[],
    ): PendingCommand {
        return new PendingCommand(
            $this->app()->container(),
            $command,
            $parameters,
        );
    }

    // Call an Artisan command with real output and return its exit code.
    public function realArtisan(
        string $command,
        vec<string> $parameters = vec[],
    ): Awaitable<int> {
        return $this->app()->get<Kernel>()->call($command, $parameters);
    }
}
