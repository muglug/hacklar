namespace HackCompat\Notifications;

// A stored notification that can be marked read or unread: what
// DatabaseNotificationCollection holds, whatever the generated model.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Each generated notification model implements it. */
interface ReadableNotification {
    public function markAsRead(): Awaitable<void>;

    public function markAsUnread(): Awaitable<void>;
}
