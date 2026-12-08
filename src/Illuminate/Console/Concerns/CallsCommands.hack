namespace Illuminate\Console\Concerns;

use namespace HH\Lib\{IO, Vec};
use type Illuminate\Console\OutputStyle;

/**
 * Laravel's helpers for running another command from a command. Commands
 * are resolved by name through the console application the command was
 * registered with, and arguments are the command line tokens after the
 * name (positional arguments and --options), where Laravel takes an
 * array keyed by parameter name. The silent variants write to discarded
 * in-memory handles in place of NullOutput.
 */
trait CallsCommands {
    abstract public function getOutput(): OutputStyle;

    abstract protected function resolveCommand(
        string $command,
    ): \Illuminate\Console\Application;

    public function call(
        string $command,
        vec<string> $arguments = vec[],
    ): Awaitable<int> {
        return $this->runCommand($command, $arguments, $this->getOutput());
    }

    public function callSilent(
        string $command,
        vec<string> $arguments = vec[],
    ): Awaitable<int> {
        $discard = new IO\MemoryHandle();
        return $this->runCommand(
            $command,
            $arguments,
            OutputStyle::scripted(
                new IO\MemoryHandle(),
                $discard,
                $discard,
                false,
            ),
        );
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function callSilently(
        string $command,
        vec<string> $arguments = vec[],
    ): Awaitable<int> {
        return $this->callSilent($command, $arguments);
    }

    protected function runCommand(
        string $command,
        vec<string> $arguments,
        OutputStyle $output,
    ): Awaitable<int> {
        return $this->resolveCommand($command)
            ->run(
                $this->createInputFromArguments(
                    Vec\concat(vec[$command], $arguments),
                ),
                $output,
            );
    }

    // The caller's --no-interaction and verbosity carry over, as Laravel's
    // context() does; the output's settings already hold them, so the
    // tokens pass through unchanged.
    protected function createInputFromArguments(
        vec<string> $arguments,
    ): vec<string> {
        return $arguments;
    }
}
