namespace Hacklar;

use namespace HH\Lib\Regex;

final class SmsChannel implements \Hacklar\NotificationChannel {
    public function __construct(
        private \Hacklar\HttpClient $http,
        private string $token,
        private string $sender,
    ) {}
    public function send(
        string $to,
        string $subject,
        string $text,
    ): Awaitable<void> {
        return $this->deliver($to, $subject, $text, null);
    }

    public function sendQueued(
        string $to,
        string $subject,
        string $text,
        string $idempotencyKey,
    ): Awaitable<void> {
        invariant(
            Regex\matches($idempotencyKey, re'/^[a-zA-Z0-9_-]{1,128}$/D'),
            'Invalid SMS idempotency key',
        );
        return $this->deliver($to, $subject, $text, $idempotencyKey);
    }

    private async function deliver(
        string $to,
        string $subject,
        string $text,
        ?string $idempotencyKey,
    ): Awaitable<void> {
        $headers = dict[
            'Authorization' => 'Bearer '.$this->token,
            'Content-Type' => 'application/json',
        ];
        if ($idempotencyKey is nonnull)
            $headers['Idempotency-Key'] = $idempotencyKey;
        $response = await $this->http->request(
            'POST',
            'https://api.telnyx.com/v2/messages',
            $headers,
            \json_encode(dict[
                'from' => $this->sender,
                'to' => $to,
                'text' => $subject."\n".$text,
            ]) as string,
        );
        invariant(
            $response['status'] >= 200 && $response['status'] < 300,
            'SMS service returned HTTP %d',
            $response['status'],
        );
    }
}
