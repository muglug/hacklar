namespace Illuminate\Broadcasting;

use type Illuminate\Contracts\Broadcasting\ShouldBroadcast;

/**
 * Laravel's unique broadcast job. The lock's ID, duration and cache come
 * from HackCompat\Broadcasting\UniqueBroadcast where Laravel reads the
 * event's uniqueId, uniqueFor and uniqueVia methods, properties or the
 * UniqueFor attribute. uniqueJob() is the descriptor Illuminate\Bus\UniqueLock
 * takes; the queued job carries the lock's owner, and the worker releases
 * the lock once the broadcast has run.
 */
final class UniqueBroadcastEvent
    extends BroadcastEvent
    implements \Illuminate\Contracts\Broadcasting\ShouldBeUnique {
    // The unique lock identifier.
    public string $uniqueId = '';

    // The number of seconds the unique lock should be maintained.
    public int $uniqueFor = 0;

    // Create a new event instance.
    public function __construct(ShouldBroadcast $event) {
        if ($event is \HackCompat\Broadcasting\UniqueBroadcast) {
            $this->uniqueId .= $event->uniqueId();
            $this->uniqueFor = $event->uniqueFor();
        }
        parent::__construct($event);
    }

    // Resolve the cache implementation that should manage the event's uniqueness.
    public function uniqueVia(): \Illuminate\Cache\Repository {
        $event = $this->event;
        $cache = $event is \HackCompat\Broadcasting\UniqueBroadcast
            ? $event->uniqueVia()
            : null;
        return $cache ??
            \Illuminate\Container\Container::getInstance()
                ->get<\Illuminate\Cache\Repository>();
    }

    // Hack-only: the lock descriptor for Illuminate\Bus\UniqueLock.
    public function uniqueJob(): \HackCompat\Bus\UniqueJob {
        return new \HackCompat\Bus\UniqueJob(
            nameof self,
            $this->uniqueId,
            $this->uniqueFor,
            $this->uniqueVia(),
            $this->displayName(),
        );
    }

    // Hack-only: record the acquired lock's owner in the queued snapshot.
    public function lockedBy(\HackCompat\Bus\UniqueJob $lock): void {
        $this->broadcast['unique'] = shape(
            'id' => $this->uniqueId,
            'for' => $this->uniqueFor,
            'owner' => $lock->uniqueLockOwner,
        );
    }
}
