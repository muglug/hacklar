namespace Illuminate\Notifications;

/**
 * Laravel's HasDatabaseNotifications, for models. Laravel defines the
 * notifications() morphMany relation here; Hack models declare it in their
 * schema JSON (a morph_many to the notifications table), and bin/models
 * generates it with the read and unread scopes of DatabaseNotification.
 * This trait routes the database channel to the model's rows in the
 * notifications table, under the model's morph alias (override
 * notificationMorphType() when the schema uses a different alias).
 */
trait HasDatabaseNotifications
    implements \HackCompat\Notifications\RoutesDatabaseNotifications {
    abstract public function getConnection(): \Hacklar\Executor;

    abstract public function getKey(): mixed;

    // The notifiable_type the model's notifications are stored under.
    private function notificationMorphType(): string {
        return \Illuminate\Database\Eloquent\Relations\Relation::getMorphAlias(
            static::class,
        );
    }

    public function routeNotificationForDatabase(
        ?Notification $_notification,
    ): ?\HackCompat\Notifications\DatabaseNotificationStore {
        return new \HackCompat\Notifications\DatabaseNotificationTable(
            $this->getConnection(),
            $this->notificationMorphType(),
            $this->getKey() as arraykey,
        );
    }
}
