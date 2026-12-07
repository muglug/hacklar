namespace Illuminate\Process;

use namespace HH\Lib\Dict;

/**
 * A fluent builder for Factory::run and Factory::start options. Commands
 * are argument vectors; there is no shell string form.
 */
final class PendingProcess {
    private vec<string> $command = vec[];
    private \Hacklar\ProcessOptions $options = shape();

    public function __construct(private Factory $factory) {}

    public function command(vec<string> $command): this {
        $this->command = $command;
        return $this;
    }

    public function path(string $path): this {
        $this->options['cwd'] = $path;
        return $this;
    }

    public function timeout(int $seconds): this {
        invariant($seconds > 0, 'Invalid process timeout');
        $this->options['timeout_ms'] = $seconds * 1000;
        return $this;
    }

    public function forever(): this {
        $this->options['timeout_ms'] = 0;
        return $this;
    }

    // Merges into the environment; a null value unsets the variable.
    public function env(dict<string, ?string> $environment): this {
        $this->options['env'] =
            Dict\merge($this->options['env'] ?? dict[], $environment);
        return $this;
    }

    public function input(string $input): this {
        $this->options['input'] = $input;
        return $this;
    }

    public function run(
        ?vec<string> $command = null,
        ?(function(bool, string): void) $output = null,
    ): Awaitable<\Hacklar\ProcessResult> {
        return $this->factory
            ->run($this->resolve($command), $this->withOutput($output));
    }

    public function start(
        ?vec<string> $command = null,
        ?(function(bool, string): void) $output = null,
    ): InvokedProcess {
        return $this->factory
            ->start($this->resolve($command), $this->withOutput($output));
    }

    private function resolve(?vec<string> $command): vec<string> {
        if ($command is nonnull) $this->command = $command;
        return $this->command;
    }

    private function withOutput(
        ?(function(bool, string): void) $output,
    ): \Hacklar\ProcessOptions {
        $options = $this->options;
        if ($output is nonnull) $options['output'] = $output;
        return $options;
    }
}
