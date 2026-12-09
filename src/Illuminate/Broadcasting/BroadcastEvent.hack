namespace Illuminate\Broadcasting;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type Illuminate\Contracts\Broadcasting\{
    Factory as BroadcastingFactory,
    ShouldBroadcast,
};
use type Illuminate\Contracts\Support\Arrayable;

// What a queued broadcast carries: the event's name, channels, broadcaster
// connections and payload, read when the event was queued.
type QueuedBroadcast = shape(
    'event' => string,
    'name' => string,
    'channels' => vec<string>,
    'connections' => vec<?string>,
    'payload' => dict<string, mixed>,
    ?'unique' => shape('id' => string, 'for' => int, 'owner' => string),
);

/**
 * Laravel's broadcast job. Laravel serializes the event into the job and
 * reads its name, channels and payload when the job runs; Hack cannot
 * rebuild an object from its class name, so the job reads them when it is
 * created and carries that snapshot (QueuedBroadcast) as JSON. The payload
 * must be JSON-encodable.
 *
 * Other Hack differences:
 * - The optional event methods Laravel finds with method_exists are the
 *   HackCompat\Broadcasting interfaces. Without broadcastWith(), the payload
 *   is the event's public properties, read with get_object_vars() where
 *   Laravel uses reflection.
 * - broadcastOn() returns a vec of channels, so channels cannot be keyed by
 *   connection; a payload keyed by connection still is.
 * - The tries, timeout, backoff and max-exceptions attributes are read from the event class when the job is created, as
 *   Laravel's constructor does; the worker's registration of the job
 *   decides its retries, as for every Hack job. middleware(), failed() and
 *   getConnectionChannels() are not ported: they need the event on the
 *   worker, and broadcastOn() channels are not keyed by connection.
 * - Queue it with toQueuedCommand() through the bus, and register the worker
 *   handler with BroadcastEvent::register().
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] UniqueBroadcastEvent extends it. */
class BroadcastEvent implements \Illuminate\Contracts\Queue\ShouldQueue {
    use \Illuminate\Bus\Queueable;
    use \Illuminate\Queue\Attributes\ReadsQueueAttributes;

    // The number of times the job may be attempted.
    public ?int $tries = null;

    // The number of seconds the job can run before timing out.
    public ?int $timeout = null;

    // The number of seconds to wait before retrying the job.
    public ?vec<int> $backoff = null;

    // The maximum number of unhandled exceptions to allow before failing.
    public ?int $maxExceptions = null;

    // The job name; it addresses queued broadcasts already in the queue store.
    const string JOB = 'broadcast.event';

    // The event instance (null for a job read from the queue).
    public ?ShouldBroadcast $event = null;

    // Delete the job if its models no longer exist.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
    public bool $deleteWhenMissingModels = true;

    // Hack-only: the snapshot the job broadcasts.
    public QueuedBroadcast $broadcast = shape(
        'event' => '',
        'name' => '',
        'channels' => vec[],
        'connections' => vec[null],
        'payload' => dict[],
    );

    // Create a new job handler instance.
    public function __construct(?ShouldBroadcast $event = null) {
        if ($event is null) return;
        $this->event = $event;
        $class = \HH\classname_to_class(\get_class($event));
        $this->tries = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\Tries::class,
        )?->tries;
        $this->timeout = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\Timeout::class,
        )?->timeout;
        $this->backoff = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\Backoff::class,
        )?->backoff;
        $this->maxExceptions = static::getAttributeValue(
            $class,
            \Illuminate\Queue\Attributes\MaxExceptions::class,
        )?->maxExceptions;
        $this->broadcast = shape(
            'event' => \get_class($event),
            'name' => $event is \HackCompat\Broadcasting\HasBroadcastName
                ? $event->broadcastAs()
                : \get_class($event),
            'channels' => Vec\map($event->broadcastOn(), $c ==> $c->name),
            'connections' => $event
                is \HackCompat\Broadcasting\BroadcastsViaConnections
                ? $event->broadcastConnections()
                : vec[null],
            'payload' => $this->getPayloadFromEvent($event),
        );
        if ($event is \Illuminate\Contracts\Events\ShouldDispatchAfterCommit)
            $this->afterCommit = true;
    }

    // Prepare the instance for cloning.
    public function __clone(): void {
        $event = $this->event;
        if ($event is nonnull) $this->event = clone $event;
    }

    // Handle the queued job.
    public async function handle(
        BroadcastingFactory $manager,
    ): Awaitable<void> {
        $broadcast = $this->broadcast;
        if (C\is_empty($broadcast['channels'])) return;
        foreach ($broadcast['connections'] as $connection) {
            await $manager->connection($connection)
                ->broadcast(
                    $broadcast['channels'],
                    $broadcast['name'],
                    $this->getConnectionPayload(
                        $broadcast['payload'],
                        $connection,
                    ),
                );
        }
    }

    // Get the payload for the given event.
    protected function getPayloadFromEvent(
        ShouldBroadcast $event,
    ): dict<string, mixed> {
        if ($event is \HackCompat\Broadcasting\HasBroadcastPayload) {
            $payload = $event->broadcastWith();
            if ($payload is nonnull) {
                $payload['socket'] = $event
                    is \HackCompat\Broadcasting\BroadcastsToOthers
                    ? $event->broadcastSocket()
                    : null;
                return $payload;
            }
        }
        $payload = dict[];
        foreach (\get_object_vars($event) as $name => $value)
            $payload[(string)$name] = $this->formatProperty($value);
        unset($payload['broadcastQueue']);
        return $payload;
    }

    // Format the given value for a property.
    protected function formatProperty(mixed $value): mixed {
        if ($value is Arrayable<_, _>) return $value->toArray();
        return $value;
    }

    // Get the payload for the given connection.
    protected function getConnectionPayload(
        dict<string, mixed> $payload,
        ?string $connection,
    ): dict<string, mixed> {
        $forConnection = $payload[$connection ?? ''] ?? null;
        $connectionPayload = $forConnection is dict<_, _>
            ? Dict\map_keys($forConnection, $key ==> (string)$key)
            : $payload;
        $socket = $payload['socket'] ?? null;
        if ($socket is nonnull) $connectionPayload['socket'] = $socket;
        return $connectionPayload;
    }

    // Get the display name for the queued job.
    public function displayName(): string {
        return $this->broadcast['event'];
    }

    // Hack-only: the bus command that pushes this job.
    public function toQueuedCommand(): \Hacklar\QueuedCommand {
        $entry = shape(
            'name' => self::JOB,
            'payload' => \Hacklar\QueuedCommand::encodeJson($this->broadcast),
        );
        $delay = $this->delay;
        if ($delay is nonnull && $delay > 0) $entry['delay'] = $delay;
        return $this->withJobOptions(
            new \Hacklar\QueuedCommand($entry, $this->connection, $this->queue),
        );
    }

    /**
     * Hack-only: register the job's handler on a queue. The broadcasting
     * factory is resolved when a job runs. A unique broadcast releases its
     * lock in the factory's cache (the container's) once it has run.
     */
    public static function register(
        \Hacklar\JobQueue $jobs,
        (function(): BroadcastingFactory) $manager,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(): \Illuminate\Cache\Repository) $cache = null,
    ): void {
        $jobs->register(self::JOB, async $payload ==> {
            try {
                $job = self::fromPayload($payload);
            } catch (\Throwable $_) {
                throw new \Illuminate\Queue\InvalidPayloadException(
                    'Invalid queued broadcast',
                );
            }
            try {
                await $job->handle($manager());
            } catch (BroadcastException $error) {
                $status = (int)$error->getCode();
                if (
                    $status >= 400 &&
                    $status < 500 &&
                    $status !== 408 &&
                    $status !== 429
                )
                    throw new \Illuminate\Queue\ManuallyFailedException(
                        $error->getMessage(),
                        0,
                        $error,
                    );
                throw $error;
            }
            $unique = $job->broadcast['unique'] ?? null;
            if ($unique is null) return;
            $repository = $cache is null
                ? \Illuminate\Container\Container::getInstance()
                    ->get<\Illuminate\Cache\Repository>()
                : $cache();
            $lock = new \HackCompat\Bus\UniqueJob(
                nameof UniqueBroadcastEvent,
                $unique['id'],
                $unique['for'],
                null,
                $job->displayName(),
            );
            $lock->uniqueLockOwner = $unique['owner'];
            await (new \Illuminate\Bus\UniqueLock($repository))->release($lock);
        });
    }

    // Hack-only: the job a queued payload describes.
    private static function fromPayload(string $payload): BroadcastEvent {
        $fields = \Hacklar\QueuedCommand::stringKeyed(
            \Hacklar\QueuedCommand::decodeJson($payload),
        );
        $broadcast = shape(
            'event' => ($fields['event'] ?? null) as string,
            'name' => ($fields['name'] ?? null) as string,
            'channels' => Vec\map(
                ($fields['channels'] ?? null) as vec<_>,
                $channel ==> $channel as string,
            ),
            'connections' => Vec\map(
                ($fields['connections'] ?? null) as vec<_>,
                $connection ==> $connection as ?string,
            ),
            'payload' =>
                \Hacklar\QueuedCommand::stringKeyed($fields['payload'] ?? null),
        );
        $unique = $fields['unique'] ?? null;
        if ($unique is nonnull) {
            $unique = \Hacklar\QueuedCommand::stringKeyed($unique);
            $broadcast['unique'] = shape(
                'id' => ($unique['id'] ?? null) as string,
                'for' => ($unique['for'] ?? null) as int,
                'owner' => ($unique['owner'] ?? null) as string,
            );
        }
        invariant(
            Str\length($broadcast['name']) > 0,
            'A queued broadcast needs an event name',
        );
        $job = new BroadcastEvent();
        $job->broadcast = $broadcast;
        return $job;
    }
}
