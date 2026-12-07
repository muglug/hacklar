namespace Illuminate\Process;

type PoolOutput = (function(arraykey, bool, string): void);

/**
 * Laravel's pool callback calls `$pool->as('key')->command(...)` through a
 * pending process; here the callback adds each command with `command()` or
 * `as()`, which take the argv and options directly. Pooled processes
 * always run for real, as the factory's fakes answer `run()` only.
 */
final class Pool {
    private dict<arraykey, (vec<string>, \Hacklar\ProcessOptions)> $pending =
        dict[];

    public function __construct(
        private Factory $factory,
        (function(Pool): void) $callback,
    ) {
        $callback($this);
    }

    // Adds a command under the next integer key, as PHP's $pool[] would.
    public function command(
        vec<string> $argv,
        \Hacklar\ProcessOptions $options = shape(),
    ): this {
        $next = 0;
        foreach ($this->pending as $key => $_) {
            if ($key is int && $key >= $next) $next = $key + 1;
        }
        $this->pending[$next] = tuple($argv, $options);
        return $this;
    }

    public function as(
        string $key,
        vec<string> $argv,
        \Hacklar\ProcessOptions $options = shape(),
    ): this {
        $this->pending[$key] = tuple($argv, $options);
        return $this;
    }

    public function start(?PoolOutput $output = null): InvokedProcessPool {
        $invoked = dict[];
        foreach ($this->pending as $key => list($argv, $options)) {
            if ($output is nonnull)
                $options['output'] = (bool $error, string $chunk) ==>
                    $output($key, $error, $chunk);
            $invoked[$key] = $this->factory->start($argv, $options);
        }
        return new InvokedProcessPool($invoked);
    }

    public function run(): Awaitable<ProcessPoolResults> {
        return $this->start()->wait();
    }

    public function wait(): Awaitable<ProcessPoolResults> {
        return $this->run();
    }
}
