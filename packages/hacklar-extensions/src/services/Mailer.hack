namespace Hacklar;

interface Mailer extends \Hacklar\NotificationChannel {
    public function deliver(\Hacklar\MailMessage $message): Awaitable<void>;
}
