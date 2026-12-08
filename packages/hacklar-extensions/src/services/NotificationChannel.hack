namespace Hacklar;

interface NotificationChannel {
    public function send(
        string $to,
        string $subject,
        string $text,
    ): Awaitable<void>;
}
