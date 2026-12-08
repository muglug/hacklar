namespace Illuminate\Notifications;

/**
 * Laravel's collection of database notifications: an Eloquent collection
 * of notification models that can be marked read or unread. Marking is
 * asynchronous and runs in order.
 */
final class DatabaseNotificationCollection<
    TModel as \HackCompat\Notifications\ReadableNotification,
> extends \Illuminate\Database\Eloquent\Collection<TModel> {
    // Mark all notifications as read.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function markAsRead(): Awaitable<void> {
        foreach ($this->items as $notification)
            await $notification->markAsRead();
    }

    // Mark all notifications as unread.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function markAsUnread(): Awaitable<void> {
        foreach ($this->items as $notification)
            await $notification->markAsUnread();
    }
}
