namespace Illuminate\Console\Concerns;

use namespace HH\Lib\{IO, Str, Vec};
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

    abstract protected function restorePrompts(): void;

    protected async function runCommand(
        string $command,
        vec<string> $arguments,
        OutputStyle $output,
    ): Awaitable<int> {
        $result = await $this->resolveCommand($command)
            ->run(
                $this->createInputFromArguments(
                    Vec\concat(vec[$command], $arguments),
                ),
                $output,
            );

        $this->restorePrompts();

        return $result;
    }

    // The command line tokens, after the caller's context options.
    protected function createInputFromArguments(
        vec<string> $arguments,
    ): vec<string> {
        $context = vec[];
        foreach ($this->context() as $option => $_) {
            $context[] = $option === '--verbose'
                ? '-'.Str\repeat('v', $this->getOutput()->verbosity)
                : $option;
        }
        return Vec\concat($context, $arguments);
    }

    /**
     * Get all of the context passed to the command: --no-interaction,
     * --quiet and --verbose. The console application keeps these on the
     * command's output rather than its input, so they are read from there;
     * a nested command's tokens repeat the verbosity level (-vv). ANSI
     * options are not ported.
     */
    protected function context(): dict<string, bool> {
        $output = $this->getOutput();
        $context = dict[];
        if (!$output->interactive) $context['--no-interaction'] = true;
        if ($output->verbosity < 0) $context['--quiet'] = true;
        else if ($output->verbosity > 0) $context['--verbose'] = true;
        return $context;
    }
}
