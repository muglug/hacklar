namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str};

final class MailWorkerFixture {
    public ?Hacklar\JobQueue $queue = null;
    public ?\Illuminate\Container\Container $services = null;
}

<<__EntryPoint>>
async function mail_delivery_test(): Awaitable<void> {
    await mail_fake_assertions_test();
    await using ($disk = Hacklar\Testing\FakeDisk::create()) {
        $storage = new \Illuminate\Filesystem\FilesystemManager(
            'private',
            'https://example.test',
        );
        $underlying = $disk->disk;
        $storage->add('private', $_ ==> $underlying);
        $worker = new MailWorkerFixture();
        $previousKey = Str\repeat('p', 32);
        $original = new \Illuminate\Encryption\Encrypter(
            $previousKey,
            Hacklar\Cipher::AES256CBC,
        );
        $rotated = (
            new \Illuminate\Encryption\Encrypter(
                Str\repeat('k', 32),
                Hacklar\Cipher::AES256CBC,
            )
        )->previousKeys(vec[$previousKey]);
        $binary = "\x00\xff".'embedded';
        $message = shape(
            'to' => vec['recipient@example.test'],
            'subject' => 'Delivery notice',
            'text' => 'Details',
            'from' => 'notices@example.test',
            'html' => '<p>Details</p>',
            'cc' => vec['copy@example.test'],
            'bcc' => vec['audit@example.test'],
            'reply_to' => vec['reply@example.test'],
            'headers' => dict[
                'List-Unsubscribe' => '<https://example.test/unsubscribe>',
            ],
            'tags' => dict['category' => 'delivery_notice'],
            'attachments' => vec[shape(
                'name' => 'embedded.bin',
                'type' => 'application/octet-stream',
                'bytes' => $binary,
            )],
        );
        $stored = vec[shape(
            'disk' => 'private',
            'key' => 'notices/report.txt',
            'name' => 'Report.txt',
            'type' => 'text/plain',
            'cid' => 'report',
        )];
        $template = shape(
            'to' => vec['recipient@example.test'],
            'subject' => '',
            'text' => '',
            'resend_template' => shape(
                'id' => 'shipping',
                'variables' => dict['ORDER_ID' => 73, 'COURIER' => 'Acme'],
            ),
        );
        $client = await Hacklar\Testing\Client::create(
            \App\migrations(),
            $db ==> {
                $app = \App\application($db);
                $app->withServices($services ==> {
                    $worker->services = $services;
                    $services->instance<\Illuminate\Encryption\Encrypter>(
                        $original,
                    );
                    $services->instance<
                        \Illuminate\Filesystem\FilesystemManager,
                    >($storage);
                });
                $app->withRouting(($router, $services) ==> {
                    $queue = $services->get<Hacklar\JobQueue>();
                    $worker->queue = $queue;
                    $delivery = $services->get<Hacklar\MailDelivery>();
                    $router->addRoute(
                        Hacklar\Method::POST,
                        '/_test/mail/send',
                        async $_ ==> {
                            await $delivery->send($message, $stored);
                            return \Illuminate\Http\Response::json(
                                dict['sent' => true],
                            );
                        },
                    );
                    foreach (vec['queue', 'rollback'] as $action) {
                        $router->addRoute(
                            Hacklar\Method::POST,
                            '/_test/mail/'.$action,
                            async $_ ==> {
                                $id = await $db->transaction(async $tx ==> {
                                    $id = await $delivery->enqueue(
                                        $queue,
                                        $tx,
                                        $message,
                                        \time(),
                                        $stored,
                                    );
                                    if ($action === 'rollback')
                                        throw new Hacklar\HttpError(
                                            409,
                                            'Discard transaction',
                                        );
                                    return $id;
                                });
                                return \Illuminate\Http\Response::json(
                                    dict['id' => $id],
                                );
                            },
                        );
                    }
                    $router->addRoute(
                        Hacklar\Method::POST,
                        '/_test/mail/template',
                        async $_ ==> {
                            $id = await $db->transaction(
                                $tx ==> $delivery->enqueue(
                                    $queue,
                                    $tx,
                                    $template,
                                    \time(),
                                ),
                            );
                            return \Illuminate\Http\Response::json(
                                dict['id' => $id],
                            );
                        },
                    );
                });
                return $app;
            },
        );
        try {
            $fake = $client->fakeMailer();
            await $disk->disk->write('notices/report.txt', 'initial on disk');
            $response = await $client->request('POST', '/_test/mail/send');
            $sent = $fake->deliveries()[0] ?? null;
            $sentFiles = $sent['attachments'] ?? vec[];
            invariant(
                $response->status === 200 &&
                    ($sentFiles[1]['bytes'] ?? null) === 'initial on disk',
                'Rich mail resolves storage attachments on the HTTP send path',
            );
            await $disk->disk->delete('notices/report.txt');
            $missing = await $client->request('POST', '/_test/mail/send');
            invariant(
                $missing->status === 500 && C\count($fake->deliveries()) === 1,
                'A missing attachment prevents delivery',
            );
            $rolledBack =
                await $client->request('POST', '/_test/mail/rollback');
            $queued = await $client->request('POST', '/_test/mail/queue');
            $rows = await $client->db
                ->execute(
                    Hacklar\Sql::raw('SELECT id, name, payload FROM lara_jobs'),
                );
            $pending = $rows['rows'][0] ?? dict[];
            $queuedId =
                Hacklar\Testing\Client::jsonObject($queued)['id'] ?? null;
            $payload = ($pending['payload'] ?? null) as string;
            invariant(
                $rolledBack->status === 409 &&
                    $queued->status === 200 &&
                    C\count($rows['rows']) === 1 &&
                    C\count($fake->deliveries()) === 1 &&
                    $queuedId is string &&
                    $queuedId === ($pending['id'] ?? null) &&
                    ($pending['name'] ?? null) === Hacklar\MailDelivery::JOB &&
                    Str\starts_with($payload, Hacklar\QueuedDelivery::PREFIX) &&
                    !Str\contains($payload, 'report.txt') &&
                    !Str\contains($payload, 'recipient@example.test') &&
                    !Str\contains($payload, 'Delivery notice'),
                'Only committed mail is queued and the store cannot see its contents',
            );
            ($worker->services as nonnull)->instance<
                \Illuminate\Encryption\Encrypter,
            >($rotated);
            await $disk->disk
                ->write('notices/report.txt', 'created before delivery');
            $queue = $worker->queue as nonnull;
            invariant(
                await $queue->workOne(),
                'The rotated worker reads the previous-key mail job',
            );
            $actual = $fake->deliveries()[1] ?? null;
            $files = $actual['attachments'] ?? vec[];
            invariant(
                ($actual['html'] ?? null) === $message['html'] &&
                    ($actual['from'] ?? null) === $message['from'] &&
                    ($actual['headers'] ?? null) === $message['headers'] &&
                    ($actual['tags'] ?? null) === $message['tags'] &&
                    ($actual['reply_to'] ?? null) === $message['reply_to'] &&
                    ($actual['cc'] ?? null) === $message['cc'] &&
                    ($actual['bcc'] ?? null) === $message['bcc'] &&
                    ($files[0]['bytes'] ?? null) === $binary &&
                    ($files[1] ?? null) ===
                        shape(
                            'name' => 'Report.txt',
                            'bytes' => 'created before delivery',
                            'type' => 'text/plain',
                            'cid' => 'report',
                        ),
                'Worker reads the current file and preserves the rich envelope',
            );
            await $disk->disk->write(
                'notices/report.txt',
                Str\repeat('x', Hacklar\MailDelivery::MAX_ATTACHMENT_BYTES),
            );
            $oversized = await $client->request('POST', '/_test/mail/send');
            invariant(
                $oversized->status === 500 &&
                    C\count($fake->deliveries()) === 2,
                'Stored and inline files share the attachment byte limit',
            );
            $templateQueued =
                await $client->request('POST', '/_test/mail/template');
            invariant(
                $templateQueued->status === 200,
                'Template mail was queued',
            );
            invariant(
                await $queue->workOne(),
                'Worker processed the template mail',
            );
            invariant(
                ($fake->deliveries()[2] ?? null) === $template,
                'Queued mail preserves hosted template metadata',
            );
            await mail_queue_rollout_test($queue, $rotated, $fake, $template);
            await mail_metadata_transport_test(
                $underlying,
                $message,
                $template,
            );
        } finally {
            await $client->db->close();
        }
    }
}

async function mail_fake_assertions_test(): Awaitable<void> {
    $fake = new \Illuminate\Support\Testing\Fakes\MailFake();
    $fake->assertNothingSent();
    $fake->assertNothingOutgoing();
    invariant(!$fake->hasSent(), 'Nothing sent yet');
    await $fake->send('a@example.test', 'Welcome', 'Hi');
    await $fake->send('b@example.test', 'Welcome', 'Hi');
    await $fake->send('a@example.test', 'Receipt', 'Paid');
    $welcome = (Hacklar\MailMessage $m) ==> $m['subject'] === 'Welcome';
    $receipt = (Hacklar\MailMessage $m) ==> $m['subject'] === 'Receipt';
    $refund = (Hacklar\MailMessage $m) ==> $m['subject'] === 'Refund';
    $fake->assertSent();
    $fake->assertSent($welcome);
    $fake->assertSentTimes($welcome, 2);
    $fake->assertSentOnce($receipt);
    $fake->assertNotSent($refund);
    $fake->assertNotOutgoing($refund);
    $fake->assertSentCount(3);
    $fake->assertOutgoingCount(3);
    $failed = false;
    try {
        $fake->assertSentOnce($welcome);
    } catch (\HH\InvariantException $_) {
        $failed = true;
    }
    invariant(
        $fake->hasSent() &&
            C\count($fake->sent($welcome)) === 2 &&
            C\count($fake->sent()) === 3 &&
            $failed,
        'Mail fake assertions select messages with a callback',
    );
}

async function mail_queue_rollout_test(
    Hacklar\JobQueue $jobs,
    \Illuminate\Encryption\Encrypter $crypt,
    \Illuminate\Support\Testing\Fakes\MailFake $fake,
    Hacklar\MailMessage $template,
): Awaitable<void> {
    $legacy = \json_encode(shape('message' => $template, 'stored' => vec[]))
        as string;
    await $jobs->push(Hacklar\MailDelivery::JOB, $legacy);
    invariant(
        await $jobs->workOne(),
        'A pending legacy JSON job remains readable',
    );
    invariant(
        ($fake->deliveries()[3] ?? null) === $template,
        'Legacy mail delivers unchanged',
    );

    await $jobs->push(
        Hacklar\MailDelivery::JOB,
        Hacklar\QueuedDelivery::PREFIX.$legacy,
    );
    await expect_job_failure<Hacklar\InvalidJobPayload>($jobs);
    $other = new Hacklar\QueuedDelivery(
        \Illuminate\Notifications\ChannelManager::JOB,
        () ==> $crypt,
    );
    await $jobs->push(Hacklar\MailDelivery::JOB, $other->seal($legacy));
    await expect_job_failure<Hacklar\InvalidJobPayload>($jobs);
    $failed = await $jobs->failed();
    invariant(
        C\count($fake->deliveries()) === 4 && C\count($failed) === 2,
        'Malformed ciphertext and a wrong-purpose envelope fail without sending mail',
    );
}

async function mail_metadata_transport_test(
    \Illuminate\Filesystem\LocalFilesystemAdapter $disk,
    Hacklar\MailMessage $message,
    Hacklar\MailMessage $template,
): Awaitable<void> {
    $http = new Hacklar\Testing\FakeHttpClient(
        $_ ==> shape('status' => 200, 'body' => '{}'),
    );
    $resend =
        new Hacklar\ResendMailer($http, 'local-test', 'default@example.test');
    $ses = new Hacklar\SesMailer(
        $http,
        'https://ses.example.test',
        'default@example.test',
    );
    await $resend->deliver($message);
    await $ses->deliver($message);
    await (new Hacklar\FailoverMailer(vec[$ses, $resend]))->deliver($template);

    $calls = $http->sent();
    $resendBody = mail_transport_body($calls[0]['body'] ?? '');
    $sesBody = mail_transport_body($calls[1]['body'] ?? '');
    $sesContent = ($sesBody['Content'] ?? null) as dict<_, _>;
    $sesSimple = ($sesContent['Simple'] ?? null) as dict<_, _>;
    $templateBody = mail_transport_body($calls[2]['body'] ?? '');

    invariant(
        C\count($calls) === 3 &&
            ($resendBody['from'] ?? null) === 'notices@example.test' &&
            ($resendBody['headers'] ?? null) ===
                ($message['headers'] ?? dict[]) &&
            ($resendBody['tags'] ?? null) ===
                vec[dict['name' => 'category', 'value' => 'delivery_notice']],
        'Resend sends the message sender, header map and provider tags',
    );
    invariant(
        ($sesBody['FromEmailAddress'] ?? null) === 'notices@example.test' &&
            ($sesSimple['Headers'] ?? null) ===
                vec[dict[
                    'Name' => 'List-Unsubscribe',
                    'Value' => '<https://example.test/unsubscribe>',
                ]] &&
            ($sesBody['EmailTags'] ?? null) ===
                vec[dict['Name' => 'category', 'Value' => 'delivery_notice']],
        'SES sends custom headers on the simple content and tags on the envelope',
    );
    invariant(
        ($calls[2]['url'] ?? null) === 'https://api.resend.com/emails' &&
            ($templateBody['template'] ?? null) ===
                dict[
                    'id' => 'shipping',
                    'variables' => dict['ORDER_ID' => 73, 'COURIER' => 'Acme'],
                ] &&
            !C\contains_key($templateBody, 'text') &&
            !C\contains_key($templateBody, 'html') &&
            !C\contains_key($templateBody, 'subject'),
        'The hosted template remains Resend-only and supplies its body and subject',
    );

    await (new Hacklar\FileMailer($disk))->deliver($message);
    $name = C\onlyx(await $disk->files('', false));
    $local = mail_transport_body((await $disk->read($name)) as nonnull);
    invariant(
        ($local['from'] ?? null) === 'notices@example.test' &&
            ($local['headers'] ?? null) === ($message['headers'] ?? dict[]) &&
            ($local['tags'] ?? null) === ($message['tags'] ?? dict[]),
        'The file transport records message metadata',
    );

    $invalid = $message;
    foreach (
        vec[
            dict['Bcc' => 'unsafe@example.test'],
            dict['X-Trace' => "safe\r\nBcc: unsafe@example.test"],
            dict['X-Trace' => 'one', 'x-trace' => 'two'],
        ] as $headers
    ) {
        $invalid['headers'] = $headers;
        $rejected = false;
        try {
            await $resend->deliver($invalid);
        } catch (\HH\InvariantException $_) {
            $rejected = true;
        }
        invariant(
            $rejected,
            'Reserved, duplicate and multiline headers are rejected',
        );
    }
    invariant(
        C\count($http->sent()) === 3,
        'Invalid headers never reach Resend',
    );
}

function mail_transport_body(string $body): dict<arraykey, mixed> {
    return \json_decode($body, true, 512, \JSON_FB_HACK_ARRAYS) as dict<_, _>;
}
