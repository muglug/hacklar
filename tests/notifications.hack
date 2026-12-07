namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str, Vec};
use type HH\Lib\Ref;

type TestNotificationRecipient = shape(
    'name' => string,
    'email' => string,
    ?'mobile' => string,
);

final class NotificationProviderUnavailable extends \RuntimeException {}
final class TestNotificationRollback extends \RuntimeException {}

final class TestMobileNotifications implements Hacklar\NotificationChannel {
    public int $attempts = 0;
    public int $failures = 0;
    public vec<string> $delivered = vec[];

    public async function send(
        string $to,
        string $_subject,
        string $text,
    ): Awaitable<void> {
        $this->attempts++;
        if ($this->failures > 0) {
            $this->failures--;
            throw new NotificationProviderUnavailable('Try mobile again');
        }
        $this->delivered[] = $to.' '.$text;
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
        $app = \App\application($db);
        $mailbox = new \Illuminate\Support\Testing\Fakes\MailFake();
        $crypt = new \Illuminate\Encryption\Encrypter(
            Str\repeat('n', 32),
            Hacklar\Cipher::AES256GCM,
        );
        $app->withServices($s ==> {
            $s->instance<Hacklar\Mailer>($mailbox);
            $s->instance<\Illuminate\Encryption\Encrypter>($crypt);
        });
        $mail = $app->service<Hacklar\MailDelivery>();
        $notifications =
            $app->service<\Illuminate\Notifications\ChannelManager>();
        $mobile = new TestMobileNotifications();
        $notifications->channel('mobile', () ==> $mobile);
        $mailQueue = new Hacklar\JobQueue($db, null, null, null, 'notify-mail');
        $mobileQueue =
            new Hacklar\JobQueue($db, null, null, null, 'notify-mobile');
        $mail->register($mailQueue);
        $notifications->register($mobileQueue);
        $select = (string $channel) ==>
            $channel === 'mail' ? $mailQueue : $mobileQueue;
        $recipients = vec[
            shape(
                'name' => 'Ava',
                'email' => 'ava@example.test',
                'mobile' => '+12025550111',
            ),
            shape('name' => 'Noah', 'email' => 'noah@example.test'),
            shape('name' => 'Nobody', 'email' => ''),
        ];
        $plan = shape(
            'recipients' => $recipients,
            'routes' => (TestNotificationRecipient $recipient) ==> dict[
                'mail' => $recipient['email'],
                'mobile' => $recipient['mobile'] ?? '',
            ],
            'messages' => async (
                TestNotificationRecipient $recipient,
            ) ==> shape(
                'mail' => shape(
                    'message' => shape(
                        'to' => vec[],
                        'subject' => 'Delivery update for '.$recipient['name'],
                        'text' => 'An order update',
                        'html' => '<p>An order update</p>',
                        'tags' => dict['category' => 'order_update'],
                    ),
                ),
                'channels' => dict[
                    'mobile' => shape(
                        'subject' => 'Delivery update',
                        'text' => 'Delivery update for '.$recipient['name'],
                    ),
                ],
            ),
        );

        await $notifications->sendTo($plan);
        invariant(
            C\count($mailbox->deliveries()) === 2 &&
                $mobile->delivered ===
                    vec['+12025550111 Delivery update for Ava'],
            'Direct notifications build per recipient and skip absent routes',
        );
        $invalidPlan = $plan;
        $invalidPlan['messages'] = async (
            TestNotificationRecipient $recipient,
        ) ==> {
            if ($recipient['name'] === 'Noah')
                throw
                    new TestNotificationRollback('Cannot render notification');
            $render = $plan['messages'];
            return await $render($recipient);
        };
        try {
            await $notifications->sendTo($invalidPlan);
        } catch (TestNotificationRollback $_) {
        }
        invariant(
            C\count($mailbox->deliveries()) === 2 && $mobile->attempts === 1,
            'All messages are built before any are sent',
        );
        try {
            await $db->transaction(async $tx ==> {
                await $notifications->enqueueTo($tx, $plan, $select, \time());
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

        await $db->transaction(async $tx ==> {
            try {
                await $notifications->enqueueTo(
                    $tx,
                    $plan,
                    (string $channel) ==> {
                        if ($channel === 'mobile')
                            throw
                                new TestNotificationRollback('No mobile queue');
                        return $mailQueue;
                    },
                    \time(),
                );
            } catch (TestNotificationRollback $_) {
            }
        });
        invariant(
            (
                await $db->execute(Hacklar\Sql::raw('SELECT id FROM lara_jobs'))
            )['rows'] ===
                vec[],
            'A later routing error rolls back earlier notification staging',
        );

        $ids = await $db->transaction(
            $tx ==> $notifications->enqueueTo($tx, $plan, $select, \time()),
        );
        $rows = (
            await $db->execute(
                Hacklar\Sql::raw(
                    'SELECT id, queue_name, name, payload FROM lara_jobs ORDER BY queue_name',
                ),
            )
        )['rows'];
        invariant(
            C\count($ids) === 3 &&
                C\count($rows) === 3 &&
                ($rows[0]['queue_name'] ?? null) === 'notify-mail' &&
                ($rows[1]['queue_name'] ?? null) === 'notify-mail' &&
                ($rows[2]['queue_name'] ?? null) === 'notify-mobile' &&
                ($rows[0]['name'] ?? null) === Hacklar\MailDelivery::JOB &&
                ($rows[2]['name'] ?? null) ===
                    \Illuminate\Notifications\ChannelManager::JOB &&
                C\every(
                    $rows,
                    $row ==> Str\starts_with(
                        ($row['payload'] ?? null) as string,
                        Hacklar\QueuedDelivery::PREFIX,
                    ),
                ),
            'Fan-out stages one encrypted job per addressed channel',
        );

        $mobile->failures = 1;
        try {
            await $mobileQueue->workOne();
        } catch (NotificationProviderUnavailable $_) {
        }
        $attempts = await $db->execute(
            Hacklar\Sql::raw('SELECT attempts FROM lara_jobs WHERE id = ')
                ->then(Hacklar\Sql::value($ids[1])),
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
        $queuedMail = Vec\drop($mailbox->deliveries(), 2);
        invariant(
            C\count($queuedMail) === 2 &&
                Vec\sort(
                    Vec\map($queuedMail, $message ==> $message['to'][0]),
                ) ===
                    vec['ava@example.test', 'noah@example.test'] &&
                C\every(
                    $queuedMail,
                    $message ==> ($message['html'] ?? null) ===
                        '<p>An order update</p>' &&
                        ($message['tags'] ?? null) ===
                            dict['category' => 'order_update'],
                ),
            'Mail jobs retain the rich message and per-recipient route',
        );
        await $db->execute(
            Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0 WHERE id = ')
                ->then(Hacklar\Sql::value($ids[1])),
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
                C\count($mailbox->deliveries()) === 4 &&
                $remaining['rows'] === vec[],
            'Retry does not resend other recipient-channel deliveries',
        );
        await notification_sms_retry_test($db, $crypt);
    } finally {
        await $db->close();
    }
}

async function notification_sms_retry_test(
    \Illuminate\Database\Connection $db,
    \Illuminate\Encryption\Encrypter $crypt,
): Awaitable<void> {
    $key = new Ref<?\Illuminate\Encryption\Encrypter>(null);
    $fail = new Ref(false);
    $http = new Hacklar\Testing\FakeHttpClient(
        $_ ==> shape(
            'status' => $fail->value ? 503 : 200,
            'body' => '{}',
        ),
    );
    $dispatcher = new \Illuminate\Notifications\ChannelManager(null, () ==> {
        $configured = $key->value;
        if ($configured is null)
            throw new \InvalidArgumentException('Missing test key');
        return $configured;
    });
    // A custom name still resolves to the SMS transport at delivery.
    $dispatcher->channel(
        'mobile-sms',
        () ==> new Hacklar\SmsChannel(
            $http,
            'test-provider-token',
            '+15555550100',
        ),
    );
    $queue = new Hacklar\JobQueue($db, null, null, null, 'notify-retry');
    $dispatcher->register($queue);
    $message = shape(
        'channel' => 'mobile-sms',
        'to' => '+15555550123',
        'subject' => 'Sign-in code',
        'text' => 'Fixture secret code 203020',
    );

    await $dispatcher->send($message);
    $sent = C\lastx($http->sent());
    invariant(
        ($sent['headers']['Idempotency-Key'] ?? null) is null,
        'Direct SMS works without a queue key and retains its transport behavior',
    );
    try {
        await $db->transaction(
            $tx ==> $dispatcher->enqueue($queue, $tx, $message, \time()),
        );
        invariant_violation('Expected enqueue without encryption to fail');
    } catch (\InvalidArgumentException $_) {
    }
    $count = await $db->execute(Hacklar\Sql::raw('SELECT id FROM lara_jobs'));
    invariant(
        $count['rows'] === vec[],
        'A missing encryption key leaves no job',
    );

    $old = await $queue->push(
        \Illuminate\Notifications\ChannelManager::JOB,
        \json_encode($message) as string,
    );
    $legacyKey =
        await notification_sms_retry_delivery($db, $queue, $http, $fail, $old);
    $key->value = $crypt;
    $fresh = await $db->transaction(
        $tx ==> $dispatcher->enqueue($queue, $tx, $message, \time()),
    );
    $result = await $db->execute(
        Hacklar\Sql::raw('SELECT payload FROM lara_jobs WHERE id = ')->then(
            Hacklar\Sql::value($fresh),
        ),
    );
    $payload = ($result['rows'][0]['payload'] ?? null) as string;
    invariant(
        Str\starts_with($payload, Hacklar\QueuedDelivery::PREFIX) &&
            !Str\contains($payload, $message['text']) &&
            !Str\contains($payload, $message['to']),
        'Queued SMS stores the recipient and message encrypted',
    );
    $freshKey = await notification_sms_retry_delivery(
        $db,
        $queue,
        $http,
        $fail,
        $fresh,
    );
    invariant(
        $freshKey !== $legacyKey,
        'Independent SMS sends have different identities',
    );
    await $db->transaction(
        $tx ==> $dispatcher->enqueue($queue, $tx, $message, \time()),
    );
    invariant(await $queue->workOne(), 'The second encrypted SMS is delivered');
    $independent = C\lastx($http->sent());
    $nextKey = $independent['headers']['Idempotency-Key'] ?? null;
    invariant(
        $nextKey is string && $nextKey !== $freshKey,
        'Queueing the same text again produces a new delivery identity',
    );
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
