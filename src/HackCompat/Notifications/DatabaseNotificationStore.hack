namespace HackCompat\Notifications;

// The database channel's payload for one notification row. A channel
// subclass may add columns, as Laravel's buildPayload() overrides do.
type DatabaseNotificationPayload = shape(
    'id' => string,
    'type' => string,
    'data' => dict<string, mixed>,
    'read_at' => ?string,
    ...
);

/**
 * Where the database channel writes a notifiable's notifications: the
 * route routeNotificationFor('database') returns. Laravel returns the
 * notifiable's notifications() relation and calls create() on it.
 */
interface DatabaseNotificationStore {
    public function create(
        DatabaseNotificationPayload $payload,
    ): Awaitable<mixed>;
}
