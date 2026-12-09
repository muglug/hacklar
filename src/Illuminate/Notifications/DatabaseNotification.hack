namespace Illuminate\Notifications;

use type Illuminate\Database\Eloquent\Model;

/**
 * Laravel's database notification model, as the base class of a generated
 * model: a notifications table whose schema JSON sets
 * "database_notification" makes bin/models extend this class and implement
 * readAt() and setReadAt() over its read_at column. The notifiable()
 * relation is the table's generated morph_to. data stays the JSON text
 * column (decode it with data()); Laravel casts it to an array.
 */
abstract class DatabaseNotification<
    TFields,
    TInsert,
    TUpdate,
    TModel,
    TRelations,
>
    extends Model<TFields, TInsert, TUpdate, TModel, TRelations>
    implements \HackCompat\Notifications\ReadableNotification {
    // The "type" of the primary key ID.
    protected string $keyType = 'string';

    // Indicates if the IDs are auto-incrementing.
    protected bool $incrementing = false;

    // Model's typed newQuery(), restated so that it wins over the untyped
    // one ReadableNotification inherits from EloquentModel.
    <<__Override>>
    abstract public function newQuery(
    ): \Illuminate\Database\Eloquent\Builder<TFields, TModel, TRelations>;

    // Get the notifiable entity that the notification belongs to: the
    // table's generated notifiable morph_to, which bin/models requires.
    // Laravel returns the MorphTo relation; the generated method returns
    // its result, and notifiableRelation() the relation.
    abstract public function notifiable(): Awaitable<mixed>;

    // The read_at column's value.
    abstract public function readAt(): ?string;

    // Set the read_at column.
    abstract protected function setReadAt(?string $value): void;

    // Mark the notification as read.
    public async function markAsRead(): Awaitable<void> {
        if ($this->readAt() is null) {
            $this->setReadAt($this->freshTimestampString());
            await $this->save();
        }
    }

    // Mark the notification as unread.
    public async function markAsUnread(): Awaitable<void> {
        if ($this->readAt() is nonnull) {
            $this->setReadAt(null);
            await $this->save();
        }
    }

    // Determine if a notification has been read.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function read(): bool {
        return $this->readAt() is nonnull;
    }

    // Determine if a notification has not been read.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function unread(): bool {
        return $this->readAt() is null;
    }

    // Scope a query to only include read notifications.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function scopeRead<
        TQuery as \Illuminate\Database\Query\Builder<TFields>,
    >(TQuery $query): TQuery {
        return $query->whereRaw(
            \Hacklar\Sql::identifier('read_at')
                ->then(\Hacklar\Sql::raw(' IS NOT NULL')),
        );
    }

    // Scope a query to only include unread notifications.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function scopeUnread<
        TQuery as \Illuminate\Database\Query\Builder<TFields>,
    >(TQuery $query): TQuery {
        return $query->whereRaw(
            \Hacklar\Sql::identifier('read_at')->then(
                \Hacklar\Sql::raw(' IS NULL'),
            ),
        );
    }

    // Create a new database notification collection instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function newCollection<
        Tv as \HackCompat\Notifications\ReadableNotification,
    >(Traversable<Tv> $models): DatabaseNotificationCollection<Tv> {
        return new DatabaseNotificationCollection($models);
    }
}
