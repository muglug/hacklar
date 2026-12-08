namespace HackCompat\Notifications;

// A stored notification model that can be marked read or unread: what
// DatabaseNotificationCollection, an Eloquent collection, holds, whatever
// the generated model.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Each generated notification model implements it. */
interface ReadableNotification extends \HackCompat\Database\EloquentModel {
    public function markAsRead(): Awaitable<void>;

    public function markAsUnread(): Awaitable<void>;
}
