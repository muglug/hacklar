namespace Illuminate\Contracts\Notifications;

// One notifiable or a list of them. Laravel also takes collections.
case type Notifiables = \HackCompat\Notifications\NotifiableEntity
    | vec<\HackCompat\Notifications\NotifiableEntity>;

/**
 * Laravel's notification dispatcher. Sending is asynchronous; send() takes
 * an optional transaction that queued notifications wait for.
 */
interface Dispatcher {
    // Send the given notification to the given notifiable entities.
    public function send(
        Notifiables $notifiables,
        \Illuminate\Notifications\Notification $notification,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void>;

    // Send the given notification immediately.
    public function sendNow(
        Notifiables $notifiables,
        \Illuminate\Notifications\Notification $notification,
        ?vec<string> $channels = null,
    ): Awaitable<void>;
}
