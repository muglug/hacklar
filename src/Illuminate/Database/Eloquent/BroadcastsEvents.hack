namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\C;
use type HackCompat\Database\BroadcastableModel;
use type Illuminate\Broadcasting\{Channel, PendingBroadcast, PrivateChannel};

/**
 * Laravel's BroadcastsEvents: broadcasts the model's created, updated,
 * trashed, restored and deleted events.
 *
 * Hack differences:
 * - bin/models emits the trait for a model's "broadcasts" option and calls
 *   bootBroadcastsEvents() from the constructor, where Laravel boots
 *   traits by name.
 * - The broadcastX() methods return the PendingBroadcast without sending
 *   it, since Hack has no destructor that can await; call dispatch() on
 *   it. The model event listeners dispatch it, after the transaction
 *   commits when broadcastAfterCommit() is true and the model is on one.
 * - broadcastOn() returns channels: the default is the model's private
 *   channel, where Laravel returns the model itself.
 * - broadcastConnection(), broadcastQueue() and broadcastAfterCommit() are
 *   methods only, where Laravel also reads properties of the same names.
 * - Broadcasts go through the Broadcast facade, as Laravel's broadcast()
 *   helper resolves the broadcasting factory.
 */
trait BroadcastsEvents<
    TFields,
    TInsert,
    TUpdate,
    TModel as BroadcastableModel,
    TRelations,
> implements BroadcastableModel {
    require extends Model<TFields, TInsert, TUpdate, TModel, TRelations>;

    private static keyset<string> $broadcastingBooted = keyset[];

    <<__NeedsConcrete>>
    public static function bootBroadcastsEvents(): void {
        $class = static::class;
        if (C\contains_key(self::$broadcastingBooted, $class)) return;
        self::$broadcastingBooted[] = $class;
        static::created(
            async $model ==> {
                await self::sendBroadcast($model, $model->broadcastCreated());
                return null;
            },
        );
        static::updated(
            async $model ==> {
                await self::sendBroadcast($model, $model->broadcastUpdated());
                return null;
            },
        );
        // Only soft-deleting models fire these, as Laravel registers them
        // only when the model uses SoftDeletes.
        static::registerModelEvent(
            'trashed',
            async $model ==> {
                await self::sendBroadcast($model, $model->broadcastTrashed());
                return null;
            },
        );
        static::registerModelEvent(
            'restored',
            async $model ==> {
                await self::sendBroadcast($model, $model->broadcastRestored());
                return null;
            },
        );
        static::deleted(
            async $model ==> {
                await self::sendBroadcast($model, $model->broadcastDeleted());
                return null;
            },
        );
    }

    private static async function sendBroadcast(
        BroadcastableModel $model,
        ?PendingBroadcast $broadcast,
    ): Awaitable<void> {
        if ($broadcast is null) return;
        $connection = $model->getConnection();
        await $broadcast->dispatch(
            $model->broadcastAfterCommit() &&
            $connection is \Hacklar\Transaction
                ? $connection
                : null,
        );
    }

    public function broadcastCreated(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast {
        return $this->broadcastIfBroadcastChannelsExistForEvent(
            $this->newBroadcastableModelEvent('created'),
            'created',
            $channels,
        );
    }

    public function broadcastUpdated(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast {
        return $this->broadcastIfBroadcastChannelsExistForEvent(
            $this->newBroadcastableModelEvent('updated'),
            'updated',
            $channels,
        );
    }

    public function broadcastTrashed(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast {
        return $this->broadcastIfBroadcastChannelsExistForEvent(
            $this->newBroadcastableModelEvent('trashed'),
            'trashed',
            $channels,
        );
    }

    public function broadcastRestored(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast {
        return $this->broadcastIfBroadcastChannelsExistForEvent(
            $this->newBroadcastableModelEvent('restored'),
            'restored',
            $channels,
        );
    }

    public function broadcastDeleted(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast {
        return $this->broadcastIfBroadcastChannelsExistForEvent(
            $this->newBroadcastableModelEvent('deleted'),
            'deleted',
            $channels,
        );
    }

    protected function broadcastIfBroadcastChannelsExistForEvent(
        BroadcastableModelEventOccurred $instance,
        string $event,
        ?vec<Channel> $channels = null,
    ): ?PendingBroadcast {
        if (!Model::isBroadcasting()) return null;
        if (
            !C\is_empty($this->broadcastOn($event)) ||
            !C\is_empty($channels ?? vec[])
        )
            return \Illuminate\Support\Facades\Broadcast::event(
                $instance->onChannels($channels ?? vec[]),
            );
        return null;
    }

    public function newBroadcastableModelEvent(
        string $event,
    ): BroadcastableModelEventOccurred {
        $instance = $this->newBroadcastableEvent($event);
        $instance->connection = $this->broadcastConnection();
        $instance->queue = $this->broadcastQueue();
        $instance->afterCommit = $this->broadcastAfterCommit();
        return $instance;
    }

    protected function newBroadcastableEvent(
        string $event,
    ): BroadcastableModelEventOccurred {
        return new BroadcastableModelEventOccurred($this, $event);
    }

    public function broadcastOn(string $event): vec<Channel> {
        return vec[new PrivateChannel($this)];
    }

    public function broadcastAs(string $_event): ?string {
        return null;
    }

    public function broadcastWith(string $_event): ?dict<string, mixed> {
        return null;
    }

    public function broadcastConnection(): ?string {
        return null;
    }

    public function broadcastQueue(): ?string {
        return null;
    }

    public function broadcastAfterCommit(): bool {
        return false;
    }
}
