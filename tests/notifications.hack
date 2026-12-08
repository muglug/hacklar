namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Notifications\NotifiableEntity;
use type HH\Lib\Ref;
use type Illuminate\Notifications\{
    AnonymousNotifiable,
    ChannelManager,
    Notification,
    SendQueuedNotifications,
};

final class NotificationProviderUnavailable extends \RuntimeException {}
final class TestNotificationRollback extends \RuntimeException {}
final class OrderUpdateMail extends \Illuminate\Mail\Mailable {}

final class TestRecipient implements NotifiableEntity {
    use \Illuminate\Notifications\RoutesNotifications;

    public function __construct(
        public string $name,
        public string $email,
        public ?string $mobile = null,
    ) {}

    <<__Override>>
    public function routeNotificationFor(
        string $driver,
        ?Notification $_notification = null,
    ): mixed {
        if ($driver === 'mail')
            return $this->email === '' ? null : $this->email;
        if ($driver === 'mobile') return $this->mobile;
        return null;
    }
}

// An unregistered notifiable, which cannot be queued.
final class TestUnqueuedRecipient implements NotifiableEntity {
    public function routeNotificationFor(
        string $_driver,
        ?Notification $_notification = null,
    ): mixed {
        return 'unqueued@example.test';
    }
}

/* HAKANA_IGNORE[InterfaceSingleImplementor] Typed channel contract the test channel requires. */
interface MobileNotification {
    public function toMobile(NotifiableEntity $notifiable): string;
}

/* HAKANA_IGNORE[MissingFinalOrAbstract] The queued form extends it. */
class OrderUpdate extends Notification implements MobileNotification {
    // Mail and mobile, where the notifiable has a route for them.
    <<__Override>>
    public function via(NotifiableEntity $notifiable): vec<string> {
        return Vec\filter(
            vec['mail', 'mobile'],
            $channel ==> $notifiable->routeNotificationFor($channel) is nonnull,
        );
    }

    <<__Override>>
    public function toMail(NotifiableEntity $notifiable): mixed {
        $name = $notifiable is TestRecipient ? $notifiable->name : 'you';
        return (new OrderUpdateMail())
            ->to($notifiable->routeNotificationFor('mail') as string)
            ->subject('Delivery update for '.$name)
            ->html('<p>An order update</p>')
            ->tag('order_update');
    }

    public function toMobile(NotifiableEntity $notifiable): string {
        $name = $notifiable is TestRecipient ? $notifiable->name : 'you';
        return 'Delivery update for '.$name;
    }

    <<__Override>>
    public function viaQueues(): dict<string, string> {
        return dict['mail' => 'notify-mail', 'mobile' => 'notify-mobile'];
    }
}

final class QueuedOrderUpdate
    extends OrderUpdate
    implements \Illuminate\Contracts\Queue\ShouldQueue {}

final class TestMobileNotifications
    implements \HackCompat\Notifications\NotificationChannel {
    public int $attempts = 0;
    public int $failures = 0;
    public vec<string> $delivered = vec[];

    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        $this->attempts++;
        if ($this->failures > 0) {
            $this->failures--;
            throw new NotificationProviderUnavailable('Try mobile again');
        }
        $to = $notifiable->routeNotificationFor('mobile', $notification);
        if ($to is string && $notification is MobileNotification)
            $this->delivered[] = $to.' '.$notification->toMobile($notifiable);
        return null;
    }
}

<<__EntryPoint>>
async function notification_fanout_test(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $crypt = new \Illuminate\Encryption\Encrypter(
            Str\repeat('n', 32),
            Hacklar\Cipher::AES256GCM,
        );
        $mailQueue = new Hacklar\JobQueue($db, null, null, null, 'notify-mail');
        $mobileQueue =
            new Hacklar\JobQueue($db, null, null, null, 'notify-mobile');
        $memory = new \Illuminate\Mail\Transport\ArrayTransport();
        $services = notification_services(
            $crypt,
            $memory,
            ($_, $lane) ==> $lane === 'notify-mail' ? $mailQueue : $mobileQueue,
        );
        // Queued deliveries encrypt with the container's Encrypter, as
        // Laravel's queue does.
        \Illuminate\Container\Container::setInstance($services);
        $notifications = new ChannelManager($services);
        $mobile = new TestMobileNotifications();
        $notifications->extend('mobile', $_ ==> $mobile);
        $notifications->queuedNotifications()
            ->notification<QueuedOrderUpdate>(
                $_ ==> null,
                $_ ==> new QueuedOrderUpdate(),
            )
            ->notifiable<TestRecipient>(
                $recipient ==> vec[
                    $recipient->name,
                    $recipient->email,
                    $recipient->mobile,
                ],
                async $data ==> {
                    $fields = $data as vec<_>;
                    return new TestRecipient(
                        $fields[0] as string,
                        $fields[1] as string,
                        $fields[2] as ?string,
                    );
                },
            );
        foreach (vec[$mailQueue, $mobileQueue] as $queue)
            SendQueuedNotifications::register($queue, () ==> $notifications);
        $recipients = vec[
            new TestRecipient('Ava', 'ava@example.test', '+12025550111'),
            new TestRecipient('Noah', 'noah@example.test'),
            new TestRecipient('Nobody', ''),
        ];

        await $notifications->send($recipients, new OrderUpdate());
        invariant(
            $memory->messages()->count() === 2 &&
                $mobile->delivered ===
                    vec['+12025550111 Delivery update for Ava'],
            'Direct notifications build per recipient and skip absent routes',
        );

        try {
            await $db->transaction(async $tx ==> {
                await $notifications->send(
                    $recipients,
                    new QueuedOrderUpdate(),
                    $tx,
                );
                throw new TestNotificationRollback('Roll back notification');
            });
        } catch (TestNotificationRollback $_) {
        }
        invariant(
            (
                await $db->execute(Hacklar\Sql::raw('SELECT id FROM lara_jobs'))
            )['rows'] ===
                vec[],
            'A rolled-back transaction leaves no notification jobs',
        );

        try {
            await $db->transaction(async $tx ==> {
                await $notifications->send(
                    vec[$recipients[0], new TestUnqueuedRecipient()],
                    new QueuedOrderUpdate(),
                    $tx,
                );
            });
            invariant_violation('Expected an unregistered notifiable to fail');
        } catch (\LogicException $_) {
        }
        invariant(
            (
                await $db->execute(Hacklar\Sql::raw('SELECT id FROM lara_jobs'))
            )['rows'] ===
                vec[],
            'A later encoding error stages none of the notification jobs',
        );

        await $db->transaction(
            $tx ==>
                $notifications->send($recipients, new QueuedOrderUpdate(), $tx),
        );
        $rows = (
            await $db->execute(
                Hacklar\Sql::raw(
                    'SELECT id, queue_name, name, payload FROM lara_jobs ORDER BY queue_name, id',
                ),
            )
        )['rows'];
        invariant(
            C\count($rows) === 3 &&
                ($rows[0]['queue_name'] ?? null) === 'notify-mail' &&
                ($rows[1]['queue_name'] ?? null) === 'notify-mail' &&
                ($rows[2]['queue_name'] ?? null) === 'notify-mobile' &&
                C\every(
                    $rows,
                    $row ==> ($row['name'] ?? null) ===
                        SendQueuedNotifications::JOB &&
                        Str\starts_with(
                            ($row['payload'] ?? null) as string,
                            Hacklar\QueuedDelivery::PREFIX,
                        ) &&
                        !Str\contains(
                            ($row['payload'] ?? null) as string,
                            'ava@example.test',
                        ),
                ),
            'Fan-out stages one encrypted job per notifiable and channel',
        );
        $mobileId = ($rows[2]['id'] ?? null) as string;

        $mobile->failures = 1;
        try {
            await $mobileQueue->workOne();
        } catch (NotificationProviderUnavailable $_) {
        }
        $attempts = await $db->execute(
            Hacklar\Sql::raw('SELECT attempts FROM lara_jobs WHERE id = ')
                ->then(Hacklar\Sql::value($mobileId)),
        );
        invariant(
            Hacklar\Value::integer($attempts['rows'][0]['attempts'] ?? null) ===
                1 &&
                $mobile->attempts === 2 &&
                C\count($mobile->delivered) === 1,
            'The rejected channel delivery remains queued for retry',
        );
        invariant(
            await $mailQueue->workOne(),
            'Mail progresses after mobile failure',
        );
        invariant(
            await $mailQueue->workOne(),
            'Second recipient mail progresses',
        );
        $queuedMail = Vec\drop($memory->messages()->values()->all(), 2)
            |> Vec\map($$, $sent ==> $sent->getOriginalMessage());
        invariant(
            C\count($queuedMail) === 2 &&
                C\any(
                    $queuedMail,
                    $mail ==> $mail->getTo()[0]->getAddress() ===
                        'ava@example.test' &&
                        $mail->getSubject() === 'Delivery update for Ava',
                ) &&
                C\any(
                    $queuedMail,
                    $mail ==> $mail->getTo()[0]->getAddress() ===
                        'noah@example.test' &&
                        $mail->getSubject() === 'Delivery update for Noah',
                ) &&
                C\every(
                    $queuedMail,
                    $mail ==> $mail->getHtmlBody() === '<p>An order update</p>',
                ),
            'Mail jobs rebuild the notification and its per-recipient route',
        );
        await $db->execute(
            Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0 WHERE id = ')
                ->then(Hacklar\Sql::value($mobileId)),
        );
        invariant(
            await $mobileQueue->workOne(),
            'Only the failed channel retries',
        );
        $remaining =
            await $db->execute(Hacklar\Sql::raw('SELECT id FROM lara_jobs'));
        invariant(
            $mobile->attempts === 3 &&
                C\count($mobile->delivered) === 2 &&
                $memory->messages()->count() === 4 &&
                $remaining['rows'] === vec[],
            'Retry does not resend other recipient-channel deliveries',
        );
        await notification_sms_retry_test($db, $crypt);
    } finally {
        \Illuminate\Container\Container::setInstance(null);
        await $db->close();
    }
}

function notification_services(
    \Illuminate\Encryption\Encrypter $crypt,
    \Illuminate\Mail\Transport\ArrayTransport $memory,
    \Illuminate\Bus\QueueResolver $queues,
): \Illuminate\Container\Container {
    $services = new \Illuminate\Container\Container();
    $services->instance<\Illuminate\Encryption\Encrypter>($crypt);
    $mail = new \Illuminate\Mail\MailManager(
        $services,
        shape(
            'default' => 'memory',
            'from' => shape('address' => 'app@example.test'),
            'mailers' => dict['memory' => shape('transport' => 'memory')],
        ),
    );
    $mail->extend('memory', ($_, $_) ==> $memory);
    $services->instance<\Illuminate\Contracts\Mail\Factory>($mail);
    $services->instance<\Illuminate\Contracts\Bus\QueueingDispatcher>(
        new \Illuminate\Bus\Dispatcher($queues, null, $services),
    );
    return $services;
}

async function notification_sms_retry_test(
    \Illuminate\Database\Connection $db,
    \Illuminate\Encryption\Encrypter $crypt,
): Awaitable<void> {
    $fail = new Ref(false);
    $http = new Hacklar\Testing\FakeHttpClient(
        $_ ==> shape(
            'status' => $fail->value ? 503 : 200,
            'body' => '{}',
        ),
    );
    $queue = new Hacklar\JobQueue($db, null, null, null, 'notify-retry');
    $services = notification_services(
        $crypt,
        new \Illuminate\Mail\Transport\ArrayTransport(),
        ($_, $_) ==> $queue,
    );
    $previous = \Illuminate\Container\Container::getInstance();
    \Illuminate\Container\Container::setInstance($services);
    try {
        $dispatcher = new ChannelManager($services);
        // A custom name still resolves to the SMS transport at delivery.
        $dispatcher->extend(
            'mobile-sms',
            $_ ==> new \App\SmsChannel(
                $http,
                'test-provider-token',
                '+15555550100',
            ),
        );
        \App\QueuedTextNotification::register(
            $dispatcher->queuedNotifications(),
        );
        SendQueuedNotifications::register($queue, () ==> $dispatcher);
        $notifiable = (new AnonymousNotifiable())
            ->route('sms', '+15555550123');
        $text = 'Fixture secret code 203020';

        await $dispatcher->send(
            $notifiable,
            new \App\TextNotification(vec['mobile-sms'], 'Sign-in code', $text),
        );
        $sent = C\lastx($http->sent());
        invariant(
            ($sent['headers']['Idempotency-Key'] ?? null) is null,
            'Direct SMS works without a queue key and retains its transport behavior',
        );

        $legacy = await $queue->push(
            SendQueuedNotifications::JOB,
            \json_encode(dict['to' => '+15555550123', 'text' => $text])
                as string,
        );
        await expect_job_failure<\Illuminate\Queue\InvalidPayloadException>(
            $queue,
        );
        invariant(
            C\any(
                await $queue->failed(),
                $row ==> (string)($row['id'] ?? '') === $legacy,
            ),
            'An unencrypted queued notification fails without sending',
        );

        $queued = new \App\QueuedTextNotification(
            vec['mobile-sms'],
            'Sign-in code',
            $text,
        );
        await $db->transaction(
            $tx ==> $dispatcher->send($notifiable, $queued, $tx),
        );
        $result = await $db->execute(Hacklar\Sql::raw(
            'SELECT id, payload FROM lara_jobs WHERE failed_at IS NULL',
        ));
        $row = C\onlyx($result['rows']);
        $payload = ($row['payload'] ?? null) as string;
        invariant(
            Str\starts_with($payload, Hacklar\QueuedDelivery::PREFIX) &&
                !Str\contains($payload, $text) &&
                !Str\contains($payload, '+15555550123'),
            'Queued SMS stores the recipient and message encrypted',
        );
        $firstKey = await notification_sms_retry_delivery(
            $db,
            $queue,
            $http,
            $fail,
            ($row['id'] ?? null) as string,
        );
        await $db->transaction(
            $tx ==> $dispatcher->send($notifiable, $queued, $tx),
        );
        invariant(
            await $queue->workOne(),
            'The second encrypted SMS is delivered',
        );
        $nextKey = C\lastx($http->sent())['headers']['Idempotency-Key'] ?? null;
        invariant(
            $nextKey is string && $nextKey !== $firstKey,
            'Queueing the same text again produces a new delivery identity',
        );
    } finally {
        \Illuminate\Container\Container::setInstance($previous);
    }
}

async function notification_sms_retry_delivery(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
    Hacklar\Testing\FakeHttpClient $http,
    Ref<bool> $fail,
    string $id,
): Awaitable<string> {
    $fail->value = true;
    await expect_job_failure<\HH\InvariantException>($queue);
    $first = C\lastx($http->sent());
    $key = $first['headers']['Idempotency-Key'] ?? null;
    invariant(
        $key is string && $key !== '',
        'Queued SMS sends an idempotency key',
    );
    $fail->value = false;
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0 WHERE id = ')
            ->then(Hacklar\Sql::value($id)),
    );
    invariant(await $queue->workOne(), 'The worker retries the SMS delivery');
    $retry = C\lastx($http->sent());
    invariant(
        ($retry['headers']['Idempotency-Key'] ?? null) === $key &&
            $retry['body'] === $first['body'],
        'The provider retry receives the original identity and message',
    );
    return $key;
}
