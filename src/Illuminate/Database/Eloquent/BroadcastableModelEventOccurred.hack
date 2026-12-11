namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Str};
use type HackCompat\Database\BroadcastableModel;
use type Illuminate\Broadcasting\Channel;

/**
 * The event a BroadcastsEvents model broadcasts for a model event.
 *
 * Hack differences:
 * - broadcastOn() returns channels; Laravel turns models in the list into
 *   private channels, here the model's broadcastOn() builds them with
 *   new PrivateChannel($model).
 * - The model's optional broadcastAs() and broadcastWith() are the
 *   HackCompat\Database\BroadcastableModel methods, null for the default.
 * - It uses SerializesModels for its restoration helpers, but the
 *   broadcast job carries a snapshot of the payload (see
 *   Illuminate\Broadcasting\BroadcastEvent), as HHVM's serialize() never
 *   calls __serialize().
 * - $connection and $queue are the queue connection and queue, read
 *   through HackCompat\Broadcasting\HasBroadcastQueue; $afterCommit makes
 *   BroadcastsEvents dispatch it after the model's transaction commits.
 */
final class BroadcastableModelEventOccurred
    implements
        \Illuminate\Contracts\Broadcasting\ShouldBroadcast,
        \HackCompat\Broadcasting\HasBroadcastName,
        \HackCompat\Broadcasting\HasBroadcastPayload,
        \HackCompat\Broadcasting\HasBroadcastQueue,
        \HackCompat\Broadcasting\ShouldBroadcastNowWhen {
    use \Illuminate\Broadcasting\InteractsWithSockets;
    use \Illuminate\Queue\SerializesModels;

    protected vec<Channel> $channels = vec[];
    public ?string $connection = null;
    public ?string $queue = null;
    public bool $afterCommit = false;

    public function __construct(
        public BroadcastableModel $model,
        protected string $event,
    ) {}

    public function broadcastOn(): vec<Channel> {
        return C\is_empty($this->channels)
            ? $this->model->broadcastOn($this->event)
            : $this->channels;
    }

    public function broadcastAs(): string {
        $class = \get_class($this->model);
        $default = (Str\split($class, '\\') |> C\lastx($$)).
            Str\capitalize($this->event);
        $name = $this->model->broadcastAs($this->event);
        return $name is null || $name === '' ? $default : $name;
    }

    public function broadcastWith(): ?dict<string, mixed> {
        return $this->model->broadcastWith($this->event);
    }

    public function broadcastQueue(): ?string {
        return $this->queue;
    }

    public function broadcastQueueConnection(): ?string {
        return $this->connection;
    }

    public function onChannels(vec<Channel> $channels): this {
        $this->channels = $channels;
        return $this;
    }

    public function shouldBroadcastNow(): bool {
        $model = $this->model;
        return $this->event === 'deleted' && !$model::isSoftDeletable();
    }

    public function event(): string {
        return $this->event;
    }
}
