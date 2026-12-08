namespace App;

use namespace HH\Lib\Regex;
use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Notifications\Notification;

/**
 * The "sms" notification channel, through Telnyx. The route is the
 * notifiable's routeNotificationFor('sms') phone number. A queued
 * notification sends its id as the Idempotency-Key, so a retried job is
 * delivered once; each send of a notification gets a new id.
 */
final class SmsChannel
    implements \HackCompat\Notifications\NotificationChannel {
    public function __construct(
        private \Hacklar\HttpClient $http,
        private string $token,
        private string $sender,
    ) {}

    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        $id = $notification->id;
        if (!($notification is SmsNotification))
            throw
                new \RuntimeException('Notification is missing toSms method.');
        $to = $notifiable->routeNotificationFor('sms', $notification);
        if (!($to is string) || $to === '') return null;
        $headers = dict<string, string>[
            'Authorization' => 'Bearer '.$this->token,
            'Content-Type' => 'application/json',
        ];
        if (
            $notification is \Illuminate\Contracts\Queue\ShouldQueue &&
            $id is nonnull
        ) {
            invariant(
                Regex\matches($id, re'/^[a-zA-Z0-9_-]{1,128}$/D'),
                'Invalid SMS idempotency key',
            );
            $headers['Idempotency-Key'] = $id;
        }
        $response = await $this->http->request(
            'POST',
            'https://api.telnyx.com/v2/messages',
            $headers,
            \json_encode(dict[
                'from' => $this->sender,
                'to' => $to,
                'text' => $notification->toSms($notifiable),
            ]) as string,
        );
        invariant(
            $response['status'] >= 200 && $response['status'] < 300,
            'SMS service returned HTTP %d',
            $response['status'],
        );
        return $response;
    }
}
