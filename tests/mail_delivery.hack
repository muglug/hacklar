namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Mail\{Mailable, MailManager, SendQueuedMailable};
use type Illuminate\Mail\Transport\ArrayTransport;
use type Illuminate\Support\Testing\Fakes\MailFake;

final class MailWorkerFixture {
    public ?Hacklar\JobQueue $queue = null;
    public ?\Illuminate\Container\Container $services = null;
}

// A rich notice: every address kind, tags, metadata, a custom header, an
// inline attachment and one read from storage when the mail is sent.
final class DeliveryNotice extends Mailable {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->from('notices@example.test')
            ->to('recipient@example.test')
            ->cc('copy@example.test')
            ->bcc('audit@example.test')
            ->replyTo('reply@example.test')
            ->subject('Delivery notice')
            ->html('<p>Details</p>')
            ->text(async $_ ==> 'Details')
            ->tag('delivery_notice')
            ->metadata('category', 'delivery_notice')
            ->attachData(
                "\x00\xff".'embedded',
                'embedded.bin',
                shape('mime' => 'application/octet-stream'),
            )
            ->attachFromStorageDisk(
                'private',
                'notices/report.txt',
                'Report.txt',
                shape('mime' => 'text/plain'),
            )
            ->withSymfonyMessage($message ==> {
                $message->getHeaders()
                    ->addTextHeader(
                        'List-Unsubscribe',
                        '<https://example.test/unsubscribe>',
                    );
            });
    }
}

final class WelcomeMail extends Mailable {}
final class ReceiptMail extends Mailable {}
final class RefundMail extends Mailable {}
final class QueuedWelcomeMail
    extends Mailable
    implements \Illuminate\Contracts\Queue\ShouldQueue {}

<<__EntryPoint>>
async function mail_delivery_test(): Awaitable<void> {
    await mail_fake_assertions_test();
    await mail_manager_test();
    await mail_failover_transport_test();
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
        $transport = new ArrayTransport();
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
                    $manager = new MailManager(
                        $services,
                        shape(
                            'default' => 'array',
                            'mailers' => dict[
                                'array' => shape('transport' => 'memory'),
                            ],
                        ),
                    );
                    $manager->extend('memory', ($_, $_) ==> $transport);
                    $services->instance<\Illuminate\Contracts\Mail\Factory>(
                        $manager,
                    );
                });
                $app->withRouting(($router, $services) ==> {
                    $queue = $services->get<Hacklar\JobQueue>();
                    $worker->queue = $queue;
                    $router->addRoute(
                        Hacklar\Method::POST,
                        '/_test/mail/send',
                        async $_ ==> {
                            await $services
                                ->get<\Illuminate\Contracts\Mail\Factory>()
                                ->mailer()
                                ->send(new DeliveryNotice());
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
                                    $id = await (
                                        new SendQueuedMailable(
                                            new DeliveryNotice(),
                                        )
                                    )->enqueue($queue, $tx);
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
                });
                return $app;
            },
        );
        try {
            await $disk->disk->write('notices/report.txt', 'initial on disk');
            $response = await $client->request('POST', '/_test/mail/send');
            $sent = $transport->messages()->first()?->getOriginalMessage();
            $sentFiles = $sent?->getAttachments() ?? vec[];
            invariant(
                $response->status === 200 &&
                    ($sentFiles[1] ?? null)?->getBody() === 'initial on disk',
                'Rich mail resolves storage attachments on the HTTP send path',
            );
            await $disk->disk->delete('notices/report.txt');
            $missing = await $client->request('POST', '/_test/mail/send');
            invariant(
                $missing->status === 500 &&
                    $transport->messages()->count() === 1,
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
                    $transport->messages()->count() === 1 &&
                    $queuedId is string &&
                    $queuedId === ($pending['id'] ?? null) &&
                    ($pending['name'] ?? null) === SendQueuedMailable::JOB &&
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
            $actual = $transport->messages()->last()?->getOriginalMessage();
            invariant($actual is nonnull, 'The worker sent the queued mail');
            $files = $actual->getAttachments();
            $addresses = (vec<\HackCompat\Mime\Address> $list) ==>
                Vec\map($list, $address ==> $address->getAddress());
            $headers = $actual->getHeaders();
            invariant(
                $actual->getHtmlBody() === '<p>Details</p>' &&
                    $actual->getTextBody() === 'Details' &&
                    $actual->getSubject() === 'Delivery notice' &&
                    $addresses($actual->getFrom()) ===
                        vec['notices@example.test'] &&
                    $addresses($actual->getCc()) === vec['copy@example.test'] &&
                    $addresses($actual->getBcc()) ===
                        vec['audit@example.test'] &&
                    $addresses($actual->getReplyTo()) ===
                        vec['reply@example.test'] &&
                    $headers->getHeaderBody('List-Unsubscribe') ===
                        '<https://example.test/unsubscribe>' &&
                    $headers->getHeaderBody('X-Tag') === 'delivery_notice' &&
                    $headers->getHeaderBody('X-Metadata-category') ===
                        'delivery_notice' &&
                    C\count($files) === 2 &&
                    $files[0]->getBody() === "\x00\xff".'embedded' &&
                    $files[1]->getBody() === 'created before delivery' &&
                    $files[1]->getFilename() === 'Report.txt' &&
                    $files[1]->getContentType() === 'text/plain',
                'Worker reads the current file and preserves the rich envelope',
            );
            await mail_queue_payload_test($queue, $rotated, $transport);
            // The client's mail fake replaces the factory binding.
            $fake = $client->fakeMailer();
            $faked = await $client->request('POST', '/_test/mail/send');
            invariant($faked->status === 200, 'The faked send succeeds');
            $fake->assertSentOnce(DeliveryNotice::class);
        } finally {
            await $client->db->close();
        }
    }
}

async function mail_fake_assertions_test(): Awaitable<void> {
    $fake = new MailFake();
    $fake->assertNothingSent();
    $fake->assertNothingOutgoing();
    invariant(!$fake->hasSent(Mailable::class), 'Nothing sent yet');
    await $fake->to('a@example.test')->send(new WelcomeMail());
    await $fake->to('b@example.test')->send(new WelcomeMail());
    await $fake->to('a@example.test')->send(new ReceiptMail());
    await $fake->send(new QueuedWelcomeMail());
    $fake->assertSent(WelcomeMail::class);
    $fake->assertSent(WelcomeMail::class, 2);
    $fake->assertSent(WelcomeMail::class, 'b@example.test');
    $fake->assertSent(
        ReceiptMail::class,
        $mail ==> $mail->hasTo('a@example.test'),
    );
    $fake->assertSentTimes(WelcomeMail::class, 2);
    $fake->assertSentOnce(ReceiptMail::class);
    $fake->assertNotSent(RefundMail::class);
    $fake->assertNotSent(ReceiptMail::class, 'b@example.test');
    $fake->assertNotOutgoing(RefundMail::class);
    $fake->assertQueued(QueuedWelcomeMail::class);
    $fake->assertNotSent(QueuedWelcomeMail::class);
    $fake->assertQueuedOnce(QueuedWelcomeMail::class);
    $fake->assertQueued(
        QueuedWelcomeMail::class,
        $mail ==> $mail->usesMailer(null),
    );
    $fake->assertNotOutgoing(
        WelcomeMail::class,
        $mail ==> $mail->hasTo('c@example.test'),
    );
    $fake->assertSentCount(3);
    $fake->assertQueuedCount(1);
    $fake->assertOutgoingCount(4);
    // PendingMail and the queueing forms record queued mail on the fake.
    await $fake->driver('array')->cc('c@example.test')->queue(new RefundMail());
    await $fake->bcc('d@example.test')->later(60, new RefundMail());
    await $fake->queueOn('mail', new RefundMail());
    await $fake->laterOn('mail', 60, new RefundMail());
    await $fake->forgetMailers()
        ->to('e@example.test')
        ->sendNow(new RefundMail());
    $fake->assertQueued(RefundMail::class, 4);
    $fake->assertSent(RefundMail::class, 'e@example.test');
    invariant(
        $fake->queued(RefundMail::class, $mail ==> $mail->usesMailer('array'))
            ->count() ===
            1,
        'The fake records the mailer a queued mailable uses',
    );
    $failed = false;
    try {
        $fake->assertSentOnce(WelcomeMail::class);
    } catch (\HH\InvariantException $error) {
        $failed = $error->getMessage() ===
            'The expected ['.
            nameof WelcomeMail.
            '] mailable was sent 2 times instead of 1 time.';
    }
    invariant(
        $fake->hasSent(WelcomeMail::class) &&
            $fake->sent(WelcomeMail::class)->count() === 2 &&
            $fake->sent(Mailable::class)->count() === 4 &&
            $fake->hasQueued(QueuedWelcomeMail::class) &&
            $failed,
        'Mail fake assertions select mailables by class and callback',
    );
}

// The manager resolves, rebuilds and forgets mailers by name, and sends
// events through its dispatcher.
async function mail_manager_test(): Awaitable<void> {
    $events = new \Illuminate\Events\Dispatcher<\Illuminate\Mail\MailEvent>();
    $seen = new \HH\Lib\Ref(vec[]);
    $events->listen(async $event ==> {
        $seen->value[] = $event is \Illuminate\Mail\Events\MessageSending
            ? 'sending:'.
            ($event->message->getSubject() ?? '').
            \HH\Lib\C\count($event->data)
            : 'sent';
        return null;
    });
    $container = new \Illuminate\Container\Container();
    $manager = new MailManager(
        $container,
        shape(
            'default' => 'one',
            'mailers' => dict[
                'one' => shape('transport' => 'array'),
                'two' => shape('transport' => 'array'),
            ],
        ),
        $events,
    );
    $one = $manager->mailer();
    $manager->setDefaultDriver('two');
    $two = $manager->driver();
    $manager->purge('two');
    $rebuilt = $manager->mailer('two');
    $manager->forgetMailers();
    $onDemand = $manager->build(shape('transport' => 'array'));
    $transport = $onDemand->getSymfonyTransport();
    $onDemand->setSymfonyTransport($transport);
    await $onDemand->plain(
        async $_ ==> 'Plain body',
        dict[],
        $message ==> {
            $message->from('a@example.test')
                ->to('b@example.test')
                ->subject('Ping');
        },
    );
    invariant(
        $one !== $two &&
            $rebuilt !== $two &&
            $manager->mailer('one') !== $one &&
            $manager->getApplication() === $container &&
            $manager->setApplication($container) === $manager &&
            $transport is ArrayTransport &&
            $transport->messages()->count() === 1 &&
            $transport->flush()->count() === 0 &&
            $transport->messages()->count() === 0 &&
            $seen->value === vec['sending:Ping2', 'sent'],
        'Mailers resolve by name and send events',
    );
}

// The comma-separated MAIL_MAILER list becomes a failover mailer: a
// failing API falls through to the next transport.
async function mail_failover_transport_test(): Awaitable<void> {
    $resend = new Hacklar\Testing\FakeHttpClient(
        $_ ==> shape('status' => 503, 'body' => '{"message":"down"}'),
    );
    $ses = new Hacklar\Testing\FakeHttpClient(
        $_ ==> shape('status' => 200, 'body' => '{"MessageId":"ses-1"}'),
    );
    $manager = new MailManager(
        new \Illuminate\Container\Container(),
        shape(
            'default' => 'failover',
            'from' => shape('address' => 'notices@example.test'),
            'mailers' => dict[
                'failover' => shape(
                    'transport' => 'failover',
                    'mailers' => vec['resend', 'ses'],
                ),
                'resend' => shape(
                    'transport' => 'resend',
                    'key' => 'local-test',
                    'client' => $resend,
                ),
                'ses' => shape(
                    'transport' => 'ses-v2',
                    'region' => 'us-east-1',
                    'endpoint' => 'https://ses.example.test',
                    'client' => $ses,
                ),
            ],
        ),
    );
    $sent = await $manager->mailer()->raw('Hello', $message ==> {
        $message->to('taylor@example.test')->subject('Greeting');
    });
    $request = C\onlyx($ses->sent());
    $body = mail_json_body($request['body'] ?? '');
    invariant(
        C\count($resend->sent()) === 1 &&
            $request['url'] ===
                'https://ses.example.test/v2/email/outbound-emails' &&
            ($body['FromEmailAddress'] ?? null) === 'notices@example.test' &&
            $sent?->getOriginalMessage()
                ?->getHeaders()
                ?->getHeaderBody('X-SES-Message-ID') ===
                'ses-1',
        'A failing transport falls over to the next mailer',
    );
}

async function mail_queue_payload_test(
    Hacklar\JobQueue $jobs,
    \Illuminate\Encryption\Encrypter $crypt,
    ArrayTransport $transport,
): Awaitable<void> {
    $before = $transport->messages()->count();
    $legacy = \json_encode(dict['subject' => 'Plain']) as string;
    await $jobs->push(SendQueuedMailable::JOB, $legacy);
    await expect_job_failure<\Illuminate\Queue\InvalidPayloadException>($jobs);
    await $jobs->push(
        SendQueuedMailable::JOB,
        Hacklar\QueuedDelivery::PREFIX.$legacy,
    );
    await expect_job_failure<\Illuminate\Queue\InvalidPayloadException>($jobs);
    $other = new Hacklar\QueuedDelivery(
        \Illuminate\Notifications\SendQueuedNotifications::JOB,
        () ==> $crypt,
    );
    await $jobs->push(SendQueuedMailable::JOB, $other->seal($legacy));
    await expect_job_failure<\Illuminate\Queue\InvalidPayloadException>($jobs);
    $mine = new Hacklar\QueuedDelivery(SendQueuedMailable::JOB, () ==> $crypt);
    await $jobs->push(SendQueuedMailable::JOB, $mine->seal($legacy));
    await expect_job_failure<\Illuminate\Queue\InvalidPayloadException>($jobs);
    $failed = await $jobs->failed();
    invariant(
        $transport->messages()->count() === $before && C\count($failed) === 4,
        'Plain JSON, malformed ciphertext, a wrong-purpose envelope and a malformed mailable fail without sending mail',
    );
}

function mail_json_body(string $body): dict<arraykey, mixed> {
    return \json_decode($body, true, 512, \JSON_FB_HACK_ARRAYS) as dict<_, _>;
}
