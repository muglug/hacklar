namespace Illuminate\Queue;

use namespace HH\Lib\{C, Regex};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\{
    JobAttempted,
    JobExceptionOccurred,
    JobFailed,
    JobProcessed,
    JobProcessing,
    Looping,
    QueuePaused,
    QueueResumed,
    QueuesPaused,
    QueuesResumed,
    WorkerStarting,
    WorkerStopping,
};
use type Hacklar\QueuePauseState;

case type QueuePauseDuration = int
    | \DateTime
    | \DateTimeImmutable
    | \DateInterval;
case type JobDurationThreshold = int
    | float
    | \DateTime
    | \DateTimeImmutable
    | \DateInterval;
case type QueuePauseEvent = QueuePaused
    | QueueResumed
    | QueuesPaused
    | QueuesResumed;

final class QueueManager
    implements
        \Illuminate\Contracts\Queue\Factory,
        \Illuminate\Contracts\Queue\Monitor {
    use \Illuminate\Support\InteractsWithTime;
    use \Illuminate\Support\Queue\Concerns\ResolvesQueueRoutes;
    private ?QueuePauseState $pauseState = null;
    private ?Dispatcher<QueuePauseEvent> $pauseEvents = null;
    private ?Dispatcher<WorkerEvent> $workerEvents = null;
    private dict<string, (?\Hacklar\QueueTransportFactory, ?string)>
        $connections = dict[
            'database' => tuple(null, null),
            'sync' => tuple(null, null),
            'discard' => tuple(null, null),
        ];
    private QueueRoutes $routes;
    private dict<string, \Hacklar\ImmediateQueue> $immediate = dict[];
    private keyset<string> $resolved = keyset[];

    // Register a callback to add fields to each job payload; Laravel's
    // static hook on the base queue.
    public function createPayloadUsing(?CreatePayloadCallback $callback): void {
        Queue::createPayloadUsing($callback);
    }

    public function __construct(
        private string $defaultConnection = 'database',
        private string $defaultQueue = 'default',
    ) {
        $this->routes = new QueueRoutes();
    }

    // Sets the default queue and connection for a queued-command name.
    public function route(
        QueueRouteClasses $class,
        ?string $queue = null,
        ?string $connection = null,
    ): void {
        $this->queueRoutes()->set($class, $queue, $connection);
    }

    // Sends work for $queue to another queue and/or connection.
    public function forward(
        QueueForwards $queue,
        ?string $to = null,
        ?string $connection = null,
    ): void {
        $this->queueRoutes()->forward($queue, $to, $connection);
    }

    // The routes the bus dispatcher reads; Laravel shares them through the
    // container's queue.routes binding.
    public function queueRoutes(): QueueRoutes {
        return $this->routes;
    }

    public function usePauseState(
        QueuePauseState $state,
        ?Dispatcher<QueuePauseEvent> $events = null,
    ): this {
        $this->pauseState = $state;
        $this->pauseEvents = $events;
        return $this;
    }

    /**
     * Laravel's before/after/looping hooks listen on the application's
     * event dispatcher for the worker event class. Worker events have their
     * own typed dispatcher here, which the hooks below listen on.
     */
    public function useWorkerEvents(Dispatcher<WorkerEvent> $events): this {
        $this->workerEvents = $events;
        return $this;
    }

    private function requireWorkerEvents(): Dispatcher<WorkerEvent> {
        $events = $this->workerEvents;
        if ($events is null)
            throw new \LogicException('Queue worker events are not configured');
        return $events;
    }

    public function before(
        (function(JobProcessing): Awaitable<void>) $callback,
    ): void {
        $this->requireWorkerEvents()->listen(async $event ==> {
            if ($event is JobProcessing) await $callback($event);
        });
    }

    public function after(
        (function(JobProcessed): Awaitable<void>) $callback,
    ): void {
        $this->requireWorkerEvents()->listen(async $event ==> {
            if ($event is JobProcessed) await $callback($event);
        });
    }

    public function exceptionOccurred(
        (function(JobExceptionOccurred): Awaitable<void>) $callback,
    ): void {
        $this->requireWorkerEvents()->listen(async $event ==> {
            if ($event is JobExceptionOccurred) await $callback($event);
        });
    }

    public function looping(
        (function(Looping): Awaitable<void>) $callback,
    ): void {
        $this->requireWorkerEvents()->listen(async $event ==> {
            if ($event is Looping) await $callback($event);
        });
    }

    public function failing(
        (function(JobFailed): Awaitable<void>) $callback,
    ): void {
        $this->requireWorkerEvents()->listen(async $event ==> {
            if ($event is JobFailed) await $callback($event);
        });
    }

    public function starting(
        (function(WorkerStarting): Awaitable<void>) $callback,
    ): void {
        $this->requireWorkerEvents()->listen(async $event ==> {
            if ($event is WorkerStarting) await $callback($event);
        });
    }

    public function stopping(
        (function(WorkerStopping): Awaitable<void>) $callback,
    ): void {
        $this->requireWorkerEvents()->listen(async $event ==> {
            if ($event is WorkerStopping) await $callback($event);
        });
    }

    // Calls $handler with the job and its duration in milliseconds after
    // each attempt that ran longer than $threshold: milliseconds, a
    // DateInterval, or the time until a DateTimeInterface.
    public function whenJobRunsLongerThan(
        JobDurationThreshold $threshold,
        (function(\Hacklar\JobDelivery, float): Awaitable<void>) $handler,
    ): void {
        $milliseconds = $threshold is num
            ? (float)$threshold
            : (float)($this->secondsUntil($threshold) * 1000);
        $this->requireWorkerEvents()->listen(async $event ==> {
            if (!$event is JobAttempted) return;
            $duration = $event->duration;
            if ($duration is nonnull && $duration > $milliseconds)
                await $handler($event->job, $duration);
        });
    }

    public async function pause(
        string $connection,
        string $queue,
    ): Awaitable<void> {
        $state = $this->requirePauseState();
        await $state->pause(self::pauseScope($connection, $queue));
        await $this->dispatchPauseEvent(
            $state,
            new QueuePaused($connection, $queue),
        );
    }

    public async function pauseFor(
        string $connection,
        string $queue,
        QueuePauseDuration $ttl,
    ): Awaitable<void> {
        $state = $this->requirePauseState();
        await $state->pause(self::pauseScope($connection, $queue), $ttl);
        await $this->dispatchPauseEvent(
            $state,
            new QueuePaused($connection, $queue, $ttl),
        );
    }

    public async function pauseAll(): Awaitable<void> {
        $state = $this->requirePauseState();
        await $state->pause(null);
        await $this->dispatchPauseEvent($state, new QueuesPaused());
    }

    public async function resume(
        string $connection,
        string $queue,
    ): Awaitable<void> {
        $state = $this->requirePauseState();
        await $state->resume(self::pauseScope($connection, $queue));
        await $this->dispatchPauseEvent(
            $state,
            new QueueResumed($connection, $queue),
        );
    }

    public async function resumeAll(): Awaitable<void> {
        $state = $this->requirePauseState();
        await $state->resume(null);
        await $this->dispatchPauseEvent($state, new QueuesResumed());
    }

    public async function isPaused(
        string $connection,
        ?string $queue,
    ): Awaitable<bool> {
        if ($queue is null)
            return await $this->requirePauseState()->globallyPaused();
        return
            !C\is_empty(await $this->getPausedQueues($connection, vec[$queue]));
    }

    public function getPausedQueues(
        string $connection,
        vec<string> $queues,
    ): Awaitable<vec<string>> {
        self::validateName($connection);
        foreach ($queues as $queue)
            self::validateQueueName($queue);
        return
            $this->requirePauseState()->getPausedQueues($connection, $queues);
    }

    private static function pauseScope(
        string $connection,
        string $queue,
    ): string {
        self::validateName($connection);
        self::validateQueueName($queue);
        return $connection.':'.$queue;
    }

    private function requirePauseState(): QueuePauseState {
        $state = $this->pauseState;
        invariant($state is nonnull, 'Queue pause state is not configured');
        return $state;
    }

    private async function dispatchPauseEvent(
        QueuePauseState $state,
        QueuePauseEvent $event,
    ): Awaitable<void> {
        $events = $this->pauseEvents;
        if ($events is null) return;
        $tx = $state->currentTransaction();
        if ($tx is null) await $events->dispatch($event);
        else $events->afterCommit($tx, $event);
    }

    public function add(
        string $name,
        \Hacklar\QueueTransportFactory $connect,
        ?string $defaultQueue = null,
    ): void {
        self::validateName($name);
        invariant(
            !C\contains_key($this->connections, $name),
            'Duplicate queue connection',
        );
        if ($defaultQueue is nonnull) self::validateQueueName($defaultQueue);
        $this->connections[$name] = tuple($connect, $defaultQueue);
    }

    // Indicate that queue workers should not poll for restart or pause
    // signals, so they do not read the application cache for them.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutInterruptionPolling(): void {
        Worker::$restartable = false;
        Worker::$pausable = false;
    }

    // Laravel's extend(): addConnector() under another name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function extend(
        string $driver,
        Connectors\ConnectorInterface $connector,
        ?string $defaultQueue = null,
    ): void {
        $this->addConnector($driver, $connector, $defaultQueue);
    }

    /**
     * Add a connection opened by a connector, as Laravel's addConnector
     * registers a driver's connector. A SyncConnector or NullConnector
     * connection runs in Hacklar\JobQueue's sync or discard mode.
     */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function addConnector(
        string $driver,
        Connectors\ConnectorInterface $connector,
        ?string $defaultQueue = null,
    ): void {
        $this->add(
            $driver,
            ($db, $queue, $shortPoll) ==>
                $connector->connect($db, $queue, $shortPoll),
            $defaultQueue,
        );
        if ($connector is Connectors\SyncConnector)
            $this->immediate[$driver] = \Hacklar\ImmediateQueue::SYNC;
        else if ($connector is Connectors\NullConnector)
            $this->immediate[$driver] = \Hacklar\ImmediateQueue::DISCARD;
    }

    // Whether the named connection runs jobs at once or discards them,
    // rather than queueing them.
    public function immediateMode(string $name): ?\Hacklar\ImmediateQueue {
        return
            $this->immediate[$name] ?? \Hacklar\ImmediateQueue::coerce($name);
    }

    // Whether connection() has resolved the named connection.
    public function connected(?string $name = null): bool {
        return C\contains($this->resolved, $this->getName($name));
    }

    public function getName(?string $connection = null): string {
        return $connection ?? $this->getDefaultDriver();
    }

    public function getDefaultDriver(): string {
        return $this->defaultConnection;
    }

    public function setDefaultDriver(string $name): void {
        $this->defaultConnection = $name;
    }

    public static function validateName(string $name): void {
        invariant(
            Regex\matches($name, re'/^[A-Za-z0-9_-]{1,80}$/D'),
            'Invalid queue connection name',
        );
    }

    public static function validateQueueName(string $name): void {
        invariant(
            Regex\matches($name, re'/^[a-zA-Z0-9_-]{1,95}(?:\.fifo)?$/D'),
            'Invalid queue name',
        );
    }

    public function select(
        ?string $connection = null,
        ?string $queue = null,
    ): (string, string) {
        $name = $connection ?? $this->getDefaultDriver();
        $definition = $this->connections[$name] ?? null;
        invariant($definition is nonnull, 'Unknown queue connection %s', $name);
        $lane = $queue ?? $definition[1] ?? $this->defaultQueue;
        self::validateQueueName($lane);
        return tuple($name, $lane);
    }

    public function connection(
        \Illuminate\Database\Connection $db,
        ?string $connection = null,
        ?string $queue = null,
        bool $shortPoll = false,
    ): ?\Illuminate\Queue\Queue {
        list($name, $lane) = $this->select($connection, $queue);
        $this->resolved[] = $name;
        $factory = $this->connections[$name][0];
        $transport = $factory is null ? null : $factory($db, $lane, $shortPoll);
        return $transport is \Illuminate\Queue\RedisQueue
            ? $transport->onConnection($name)
            : $transport;
    }
}
