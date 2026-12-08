namespace Illuminate\Broadcasting;

use namespace HH\Lib\Dict;
use type Illuminate\Contracts\Support\Arrayable;

/**
 * Laravel's anonymous broadcast event. send() and sendNow() are
 * asynchronous and dispatch through the manager that created the event
 * (the container's when none is given). Dispatchable's dispatch() sends it
 * through an event dispatcher over the global container, which broadcasts
 * it as Laravel's event dispatcher does; there are no listeners.
 */
final class AnonymousEvent
    implements
        \Illuminate\Contracts\Broadcasting\ShouldBroadcast,
        \HackCompat\Broadcasting\HasBroadcastName,
        \HackCompat\Broadcasting\HasBroadcastPayload,
        \HackCompat\Broadcasting\ShouldBroadcastNowWhen {
    use \Illuminate\Foundation\Events\Dispatchable;
    use InteractsWithBroadcasting;
    use InteractsWithSockets;

    // The dispatcher anonymous events are dispatched through.
    public static function dispatcher(
    ): \Illuminate\Events\Dispatcher<AnonymousEvent> {
        return new \Illuminate\Events\Dispatcher(
            \Illuminate\Container\Container::getInstance(),
        );
    }

    // The connection the event should be broadcast on.
    protected ?string $connection = null;

    // The name the event should be broadcast as.
    protected ?string $name = null;

    // The payload the event should be broadcast with.
    protected dict<string, mixed> $payload = dict[];

    // Should the broadcast include the current user.
    protected bool $includeCurrentUser = true;

    // Indicates if the event should be broadcast synchronously.
    protected bool $shouldBroadcastNow = false;

    // Create a new anonymous broadcastable event instance.
    public function __construct(
        protected vec<Channel> $channels,
        private ?BroadcastManager $manager = null,
    ) {}

    // Set the connection the event should be broadcast on.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function via(string $connection): this {
        $this->connection = $connection;
        return $this;
    }

    // Set the name the event should be broadcast as.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function as(string $name): this {
        $this->name = $name;
        return $this;
    }

    // Set the payload the event should be broadcast with.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function with(dict<string, mixed> $payload): this {
        $this->payload = Dict\map(
            $payload,
            $p ==> $p is Arrayable<_, _> ? $p->toArray() : $p,
        );
        return $this;
    }

    // Broadcast the event to everyone except the current user.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toOthers(): this {
        $this->includeCurrentUser = false;
        return $this;
    }

    // Broadcast the event.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function sendNow(): Awaitable<void> {
        $this->shouldBroadcastNow = true;
        await $this->send();
    }

    // Broadcast the event.
    public async function send(): Awaitable<void> {
        $manager = $this->manager ??
            \Illuminate\Container\Container::getInstance()
                ->get<BroadcastManager>();
        $broadcast = $manager->event($this)->via($this->connection);
        if (!$this->includeCurrentUser) $broadcast->toOthers();
        await $broadcast->dispatch();
    }

    // Get the name the event should broadcast as.
    public function broadcastAs(): string {
        $name = $this->name;
        return $name is null || $name === '' ? 'AnonymousEvent' : $name;
    }

    // Get the payload the event should broadcast with.
    public function broadcastWith(): dict<string, mixed> {
        return $this->payload;
    }

    // Get the channels the event should broadcast on.
    public function broadcastOn(): vec<Channel> {
        return $this->channels;
    }

    // Determine if the event should be broadcast synchronously.
    public function shouldBroadcastNow(): bool {
        return $this->shouldBroadcastNow;
    }
}
