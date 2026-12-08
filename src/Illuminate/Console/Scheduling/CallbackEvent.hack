namespace Illuminate\Console\Scheduling;

use type Illuminate\Contracts\Container\Container;

/**
 * Laravel's scheduled callback. The callback is a closure returning an
 * awaitable; Laravel also takes a callable string and parameters it
 * resolves through the container. A false result is exit code 1.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's callback event; schedule extensions subclass it. */
class CallbackEvent extends Event {
    protected mixed $result = null;

    protected ?\Throwable $exception = null;

    public function __construct(
        EventMutex $mutex,
        protected (function(): Awaitable<mixed>) $callback,
        ?string $timezone = null,
        ?\Hacklar\Clock $clock = null,
    ) {
        parent::__construct($mutex, null, $timezone, $clock);
    }

    // Runs the callback, rethrowing its exception after the after
    // callbacks, and returns its result.
    <<__Override>>
    public async function run(Container $container): Awaitable<mixed> {
        await parent::run($container);
        $exception = $this->exception;
        if ($exception is nonnull) throw $exception;
        return $this->result;
    }

    <<__Override>>
    public async function shouldSkipDueToOverlapping(): Awaitable<bool> {
        if (!$this->hasDescription()) return false;
        return await parent::shouldSkipDueToOverlapping();
    }

    <<__Override>>
    public function runInBackground(): this {
        throw new \RuntimeException(
            'Scheduled closures can not be run in the background.',
        );
    }

    <<__Override>>
    protected async function execute(Container $container): Awaitable<int> {
        $this->exception = null;
        try {
            $callback = $this->callback;
            $this->result = await $callback();
            return $this->result === false ? 1 : 0;
        } catch (\Throwable $e) {
            $this->exception = $e;
            return 1;
        }
    }

    <<__Override>>
    public function withoutOverlapping(
        int $expiresAt = 1440,
        bool $releaseOnTerminationSignals = true,
    ): this {
        if ($this->description is null)
            throw new \LogicException(
                "A scheduled event name is required to prevent overlapping. Use the 'name' method before 'withoutOverlapping'.",
            );
        return parent::withoutOverlapping(
            $expiresAt,
            $releaseOnTerminationSignals,
        );
    }

    <<__Override>>
    public function onOneServer(): this {
        if ($this->description is null)
            throw new \LogicException(
                "A scheduled event name is required to only run on one server. Use the 'name' method before 'onOneServer'.",
            );
        return parent::onOneServer();
    }

    <<__Override>>
    public function getSummaryForDisplay(): string {
        return $this->description ?? 'Callback';
    }

    <<__Override>>
    public function mutexName(): string {
        return 'framework/schedule-'.\sha1($this->description ?? '');
    }

    <<__Override>>
    protected async function removeMutex(): Awaitable<void> {
        if ($this->hasDescription()) await parent::removeMutex();
    }

    private function hasDescription(): bool {
        $description = $this->description;
        return $description is nonnull && $description !== '';
    }
}
