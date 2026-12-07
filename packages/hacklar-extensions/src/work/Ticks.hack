namespace Hacklar;

use namespace HH\Lib\{C, Math, Regex, SecureRandom, Vec};
final class TickHost {
    private function __construct(
        public ?string $commandName,
        public ?string $connection,
        public vec<string> $queues,
    ) {}

    public static function command(string $name): this {
        return new \Hacklar\TickHost($name, null, vec[]);
    }

    public static function worker(
        string $connection,
        vec<string> $queues,
    ): this {
        return new \Hacklar\TickHost(null, $connection, $queues);
    }
}

final class TickContext {
    public \Illuminate\Log\Context\Repository $work;

    public function __construct(
        public ?\Hacklar\TickHost $host,
        public \Illuminate\Container\Container $services,
        public bool $shuttingDown,
    ) {
        $this->work = new \Illuminate\Log\Context\Repository();
    }
}

final class TickScope {
    private \Laravel\Task\TaskContext $timers;
    private bool $active = true;

    public function __construct(
        public \Hacklar\TickHost $host,
        public \Illuminate\Container\Container $services,
    ) {
        $this->timers = new \Laravel\Task\TaskContext();
    }

    public function running(): bool {
        return $this->active;
    }

    public function stop(): void {
        if (!$this->active) return;
        $this->active = false;
        $this->timers->cancel();
    }

    public function pause(int $milliseconds): Awaitable<void> {
        return $this->timers->pause($milliseconds);
    }
}

type TickOptions = shape(
    ?'immediately' => bool,
    ?'jitter_ms' => int,
    ?'run_on_shutdown' => bool,
    ?'when' => (function(\Hacklar\TickHost): bool),
);

type TickDefinition = shape(
    'every_ms' => int,
    'callback' => (function(\Hacklar\TickContext): Awaitable<void>),
    'options' => \Hacklar\TickOptions,
);

final class Ticks {
    private static bool $active = false;
    private dict<string, \Hacklar\TickDefinition> $ticks = dict[];

    public function __construct(
        public \Illuminate\Container\Container $services,
        private \Illuminate\Log\Logger $log,
    ) {}

    public function register(
        string $name,
        int $everyMs,
        (function(\Hacklar\TickContext): Awaitable<void>) $callback,
        \Hacklar\TickOptions $options = shape(),
    ): void {
        $jitter = $options['jitter_ms'] ?? 0;
        invariant(
            Regex\matches($name, re'/^[a-zA-Z0-9][a-zA-Z0-9_.:-]*$/D') &&
                !C\contains_key($this->ticks, $name),
            'Invalid or duplicate tick %s',
            $name,
        );
        invariant(
            $everyMs > 0 &&
                $jitter >= 0 &&
                $jitter < $everyMs &&
                $everyMs <= Math\int_div(\PHP_INT_MAX, 1000) - $jitter,
            'Invalid interval or jitter for tick %s',
            $name,
        );
        $this->ticks[$name] = shape(
            'every_ms' => $everyMs,
            'callback' => $callback,
            'options' => $options,
        );
    }

    public function runOnce(string $name): Awaitable<void> {
        invariant(!self::$active, 'Run a named tick outside a live tick scope');
        $tick = $this->ticks[$name] ?? null;
        invariant($tick is nonnull, 'Unknown tick %s', $name);
        $callback = $tick['callback'];
        return
            $callback(new \Hacklar\TickContext(null, $this->services, false));
    }

    public async function run(
        \Hacklar\TickHost $host,
        (function(\Hacklar\TickScope): Awaitable<void>) $work,
    ): Awaitable<void> {
        invariant(
            \php_sapi_name() === 'cli' && !self::$active,
            'Ticks require a single long-running CLI command',
        );
        self::$active = true;
        $scope = new \Hacklar\TickScope($host, $this->services);
        $stop = (int $_) ==> $scope->stop();
        $ticks = $this->ticks;
        try {
            invariant(
                \pcntl_signal(\SIGINT, $stop) && \pcntl_signal(\SIGTERM, $stop),
                'Cannot install CLI shutdown handlers',
            );
            $running = vec[self::watchSignals($scope)];
            foreach ($ticks as $name => $tick)
                $running[] = $this->repeat($scope, $name, $tick);
            $running[] = self::runWork($scope, $work);
            try {
                await Vec\from_async($running);
            } finally {
                foreach ($ticks as $name => $tick) {
                    if ($tick['options']['run_on_shutdown'] ?? false)
                        await $this->invoke(
                            new \Hacklar\TickContext(
                                $host,
                                $this->services,
                                true,
                            ),
                            $name,
                            $tick,
                        );
                }
            }
        } finally {
            self::$active = false;
            \pcntl_signal(\SIGINT, \SIG_DFL);
            \pcntl_signal(\SIGTERM, \SIG_DFL);
        }
    }

    private static async function runWork(
        \Hacklar\TickScope $scope,
        (function(\Hacklar\TickScope): Awaitable<void>) $work,
    ): Awaitable<void> {
        try {
            await $work($scope);
        } catch (\Laravel\Task\TaskCancelled $error) {
            if ($scope->running()) throw $error;
        } finally {
            $scope->stop();
        }
    }

    private static async function watchSignals(
        \Hacklar\TickScope $scope,
    ): Awaitable<void> {
        try {
            while ($scope->running()) {
                // An otherwise idle Asio loop needs a periodic wake to dispatch signals.
                await $scope->pause(250);
                \pcntl_signal_dispatch();
            }
        } catch (\Laravel\Task\TaskCancelled $_) {
        }
    }

    private async function repeat(
        \Hacklar\TickScope $scope,
        string $name,
        \Hacklar\TickDefinition $tick,
    ): Awaitable<void> {
        $jitter = $tick['options']['jitter_ms'] ?? 0;
        $immediate = $tick['options']['immediately'] ?? false;
        try {
            while ($scope->running()) {
                if (!$immediate) {
                    $delay =
                        $jitter === 0 ? 0 : SecureRandom\int(-$jitter, $jitter);
                    await $scope->pause($tick['every_ms'] + $delay);
                }
                $immediate = false;
                if ($scope->running())
                    await $this->invoke(
                        new \Hacklar\TickContext(
                            $scope->host,
                            $this->services,
                            false,
                        ),
                        $name,
                        $tick,
                    );
            }
        } catch (\Laravel\Task\TaskCancelled $_) {
        }
    }

    private async function invoke(
        \Hacklar\TickContext $context,
        string $name,
        \Hacklar\TickDefinition $tick,
    ): Awaitable<void> {
        $host = $context->host as nonnull;
        try {
            $when = $tick['options']['when'] ?? null;
            if ($when is nonnull && !$when($host)) return;
            $callback = $tick['callback'];
            await $callback($context);
        } catch (\Throwable $failure) {
            $exception = \get_class($failure);
            try {
                $this->log->log(
                    \Hacklar\LogLevel::ERROR,
                    'Process tick failed',
                    dict[
                        'tick' => $name,
                        'exception' => $exception,
                        'command' => $host->commandName,
                        'connection' => $host->connection,
                        'queues' => $host->queues,
                    ],
                );
            } catch (\Throwable $_) {
                \error_log('Process tick '.$name.' failed with '.$exception);
            }
        }
    }
}
