namespace Illuminate\Contracts\Notifications;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Preserve Laravel's public notifications contract. */
interface Factory {
    // Get a channel instance by name.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function channel(
        ?string $name = null,
    ): \HackCompat\Notifications\NotificationChannel;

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
