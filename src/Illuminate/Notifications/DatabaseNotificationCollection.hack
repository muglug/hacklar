namespace Illuminate\Notifications;

/**
 * Laravel's collection of database notifications. Laravel extends the
 * Eloquent collection; this extends the base collection over any stored
 * notification. Marking is asynchronous and runs in order.
 */
final class DatabaseNotificationCollection<
    Tk as arraykey,
    Tv as \HackCompat\Notifications\ReadableNotification,
> extends \Illuminate\Support\Collection<Tk, Tv> {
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
