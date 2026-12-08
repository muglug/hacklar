namespace Illuminate\Notifications;

use namespace HH\Lib\{C, Regex, Vec};
final class ChannelManager {
    use \Illuminate\Support\Traits\Conditionable;

    const string JOB = 'notification.send';
    private dict<string, (function(): \Hacklar\NotificationChannel)> $channels =
        dict[];
    private \Hacklar\QueuedDelivery $queued;

    public function __construct(
        private ?(function(): \Hacklar\MailDelivery) $mail = null,
        ?(function(): \Illuminate\Encryption\Encrypter) $queueEncryption = null,
    ) {
        $this->queued =
            new \Hacklar\QueuedDelivery(self::JOB, $queueEncryption);
    }

    public function channel(
        string $name,
        (function(): \Hacklar\NotificationChannel) $resolve,
    ): void {
        invariant(
            $name !== '' && !\HH\Lib\C\contains_key($this->channels, $name),
            'Duplicate or empty notification channel',
        );
        $this->channels[$name] = $resolve;
    }

    public async function send(
        \Hacklar\NotificationMessage $message,
    ): Awaitable<void> {
        await $this->deliver($message, null);
    }

    private function deliver(
        \Hacklar\NotificationMessage $message,
        ?string $idempotencyKey,
    ): Awaitable<void> {
        $resolve = $this->channels[$message['channel']] ?? null;
        invariant($resolve is nonnull, 'Unknown notification channel');
        $channel = $resolve();
        if ($channel is \Hacklar\SmsChannel && $idempotencyKey is nonnull)
            return $channel->sendQueued(
                $message['to'],
                $message['subject'],
                $message['text'],
                $idempotencyKey,
            );
        return $channel->send(
            $message['to'],
            $message['subject'],
            $message['text'],
        );
    }

    public async function sendTo<T>(
        \Hacklar\NotificationPlan<T> $plan,
    ): Awaitable<void> {
        $outgoing = await $this->prepare($plan);
        foreach ($outgoing as $recipient) {
            $mail = $recipient['mail'];
            if ($mail is nonnull)
                await $this->mailDelivery()
                    ->send($mail['message'], $mail['stored'] ?? vec[]);
            foreach ($recipient['channels'] as $message)
                await $this->send($message);
        }
    }

    public async function enqueueTo<T>(
        \Hacklar\Transaction $tx,
        \Hacklar\NotificationPlan<T> $plan,
        (function(string): \Hacklar\JobQueue) $selectQueue,
        int $at,
    ): Awaitable<vec<string>> {
        $outgoing = await $this->prepare($plan);
        if (C\is_empty($outgoing)) return vec[];
        return await $tx->savepoint(async $scope ==> {
            $ids = vec[];
            $queues = dict[];
            foreach ($outgoing as $recipient) {
                $mail = $recipient['mail'];
                if ($mail is nonnull) {
                    $queues['mail'] ??= $selectQueue('mail');
                    $ids[] = await $this->mailDelivery()->enqueue(
                        $queues['mail'],
                        $scope,
                        $mail['message'],
                        $at,
                        $mail['stored'] ?? vec[],
                    );
                }
                foreach ($recipient['channels'] as $message) {
                    $channel = $message['channel'];
                    $queues[$channel] ??= $selectQueue($channel);
                    $ids[] = await $this->enqueue(
                        $queues[$channel],
                        $scope,
                        $message,
                        $at,
                    );
                }
            }
            return $ids;
        });
    }

    private function mailDelivery(): \Hacklar\MailDelivery {
        $resolve = $this->mail;
        invariant(
            $resolve is nonnull,
            'Configure rich notification mail delivery',
        );
        return $resolve();
    }

    private async function prepare<T>(
        \Hacklar\NotificationPlan<T> $plan,
    ): Awaitable<vec<\Hacklar\PreparedNotification>> {
        $outgoing = vec[];
        $routes = $plan['routes'];
        $messages = $plan['messages'];
        foreach ($plan['recipients'] as $recipient) {
            $destination = $routes($recipient);
            $contents = await $messages($recipient);
            $address = $destination['mail'] ?? '';
            $mail = $address === '' ? null : ($contents['mail'] ?? null);
            if ($mail is nonnull) {
                invariant(
                    $this->mail is nonnull,
                    'Configure rich notification mail delivery',
                );
                $message = $mail['message'];
                $message['to'] =
                    Vec\unique(Vec\concat(vec[$address], $message['to']));
                \Hacklar\MessageMailer::validateMetadata($message);
                $mail['message'] = $message;
            }
            $channels = vec[];
            foreach ($contents['channels'] ?? dict[] as $name => $body) {
                $route = $destination[$name] ?? '';
                if ($route === '') continue;
                invariant(
                    $name !== 'mail',
                    'Use the rich mail field for notification email',
                );
                invariant(
                    C\contains_key($this->channels, $name),
                    'Unknown notification channel',
                );
                $channels[] = shape(
                    'channel' => $name,
                    'to' => $route,
                    'subject' => $body['subject'],
                    'text' => $body['text'],
                );
            }
            if ($mail is nonnull || !C\is_empty($channels))
                $outgoing[] = shape('mail' => $mail, 'channels' => $channels);
        }
        return $outgoing;
    }

    public function register(\Hacklar\JobQueue $jobs): void {
        $jobs->manage(
            self::JOB,
            async ($attempt, $payload) ==> {
                $opened = $this->queued->open($payload);
                list($message, $key) = self::decode($opened, $attempt->id);
                await $this->deliver($message, $key);
            },
            $_ ==> shape(),
        );
    }

    private static function decode(
        \Hacklar\OpenQueuedDelivery $opened,
        string $jobId,
    ): (\Hacklar\NotificationMessage, string) {
        try {
            $data = self::decodeObject($opened['payload']);
            if ($opened['legacy']) {
                $key = \hash('sha256', self::JOB."\0".$jobId) as string;
                return tuple($data as \Hacklar\NotificationMessage, $key);
            }
            $message = ($data['message'] ?? null)
                as \Hacklar\NotificationMessage;
            $key = ($data['delivery'] ?? null) as string;
            invariant(
                Regex\matches(
                    $key,
                    re'/^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/D',
                ),
                'Invalid notification delivery identity',
            );
            return tuple($message, $key);
        } catch (\Throwable $_) {
            throw new \Hacklar\InvalidJobPayload('Invalid queued notification');
        }
    }

    private static function decodeObject(
        string $payload,
    ): dict<arraykey, mixed> {
        return \json_decode($payload, true, 512, \JSON_FB_HACK_ARRAYS)
            as dict<_, _>;
    }

    public async function enqueue(
        \Hacklar\JobQueue $jobs,
        \Hacklar\Executor $tx,
        \Hacklar\NotificationMessage $message,
        int $at,
    ): Awaitable<string> {
        invariant(
            \HH\Lib\C\contains_key($this->channels, $message['channel']),
            'Unknown notification channel',
        );
        $payload = \json_encode(shape(
            'message' => $message,
            'delivery' => \Illuminate\Support\Str::uuid(),
        ));
        invariant($payload is string, 'Cannot encode queued notification');
        return await $jobs->enqueue(
            $tx,
            self::JOB,
            $this->queued->seal($payload),
            $at,
        );
    }
}
