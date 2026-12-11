namespace Hacklar\Test\Laravel\Mail;

use namespace HH\Lib\C;
use type Hacklar\QueuedCommand;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Bus\{Command, DispatchResult, QueueingDispatcher};
use type Illuminate\Contracts\Queue\ShouldQueue;
use type Illuminate\Mail\{Mailable, Mailer, SendQueuedMailable};
use type Illuminate\Mail\Transport\ArrayTransport;

enum MailableQueuedTestQueue: string as string {
    Emails = 'emails';
}

/**
 * Port of laravel/framework tests/Mail/MailableQueuedTest.php.
 *
 * The mailer queues through the bus dispatcher rather than a queue
 * factory, so QueueFake becomes MailableQueuedTestDispatcher, which
 * records the Hacklar\QueuedCommand each queued mailable dispatches.
 * Hack cannot serialize the mailable into the job, so the job carries an
 * encrypted snapshot (Mailable::prepareForQueue()); the attachment cases
 * open it with SendQueuedMailable::fromPayload() and check the snapshot
 * kept the attachments. The partial Mailer mocks become a real Mailer
 * over an ArrayTransport, and the stubs' Queueable trait is built into
 * Mailable. Storage attachments are read by the worker, so the
 * FilesystemManager mock is not needed. Backed enum cases are their
 * values in Hack, so the enum queue is passed to queue() directly. The
 * snapshot is sealed with the global container's Encrypter, which setUp
 * binds in place of the application key.
 *
 * Left out:
 * - testQueuedMailableForwardsMessageGroupFromMethodToQueueJob,
 *   testQueuedMailableForwardsMessageGroupFromPropertyOverridingMethodToQueueJob,
 *   testQueuedMailableForwardsDeduplicatorToQueueJob and
 *   testQueuedMailableForwardsDeduplicationIdMethodToQueueJob: message
 *   groups and deduplicators are not ported to SendQueuedMailable, and a
 *   deduplicator closure cannot be put in the job (no
 *   SerializableClosure).
 * - testQueuedMailableRespectsDelayAttribute and
 *   testDelayedQueuedMailableRespectsQueueAndConnectionAttributes: the
 *   mailable does not read the Delay attribute, so the delay is its delay
 *   property. testQueuedMailableDelayPropertyOverridesAttribute keeps its
 *   delay property half.
 * - testQueuedMailableRespectsDeleteWhenMissingModelsAndFailOnTimeoutProperties
 *   and the property half of
 *   testQueuedMailableRespectsCountCrashesAsExceptions: a Hack mailable
 *   declares no such properties, so the attributes are the only source.
 */
final class MailableQueuedTest extends TestCase {
    <<__Override>>
    protected function setUp(): void {
        $container = new \Illuminate\Container\Container();
        $container->instance<\Illuminate\Encryption\Encrypter>(
            new \Illuminate\Encryption\Encrypter(
                \HH\Lib\Str\repeat('q', 32),
                \Hacklar\Cipher::AES256CBC,
            ),
        );
        \Illuminate\Container\Container::setInstance($container);
    }

    <<__Override>>
    protected function tearDown(): void {
        \Illuminate\Container\Container::setInstance(null);
    }

    public async function testQueuedMailableSent(): Awaitable<void> {
        $queueFake = new MailableQueuedTestDispatcher();
        $mailer = self::mailer($queueFake);
        $mailable = new MailableQueuedTestQueueableStub();
        self::assertCount(0, $queueFake->pushed);
        await $mailer->send($mailable);
        self::assertPushedOn($queueFake, null);
    }

    public async function testQueuedMailableWithAttachmentSent(
    ): Awaitable<void> {
        $queueFake = new MailableQueuedTestDispatcher();
        $mailer = self::mailer($queueFake);
        $mailable = new MailableQueuedTestQueueableStub();
        $attachmentOption = shape('mime' => 'image/jpeg', 'as' => 'bar.jpg');
        $mailable->attach('foo.jpg', $attachmentOption);
        self::assertCount(1, $mailable->attachments);
        self::assertEquals(
            $mailable->attachments[0]['options'],
            $attachmentOption,
        );
        self::assertCount(0, $queueFake->pushed);
        await $mailer->send($mailable);
        self::assertPushedOn($queueFake, null);

        $job = self::job($queueFake->pushed[0]);
        self::assertSame(
            vec[shape('file' => 'foo.jpg', 'options' => $attachmentOption)],
            $job->mailable->attachments,
        );
    }

    public async function testQueuedMailableWithAttachmentFromDiskSent(
    ): Awaitable<void> {
        $queueFake = new MailableQueuedTestDispatcher();
        $mailer = self::mailer($queueFake);
        $mailable = new MailableQueuedTestQueueableStub();
        $attachmentOption = shape('mime' => 'image/jpeg', 'as' => 'bar.jpg');

        $mailable->attachFromStorage('/', 'foo.jpg', $attachmentOption);

        self::assertCount(1, $mailable->diskAttachments);
        self::assertEquals(
            $mailable->diskAttachments[0]['options'],
            $attachmentOption,
        );

        self::assertCount(0, $queueFake->pushed);
        await $mailer->send($mailable);
        self::assertPushedOn($queueFake, null);

        $job = self::job($queueFake->pushed[0]);
        self::assertSame(
            vec[shape(
                'disk' => null,
                'path' => '/',
                'name' => 'foo.jpg',
                'options' => $attachmentOption,
            )],
            $job->mailable->diskAttachments,
        );
    }

    public async function testQueuedMailableDelayPropertyOverridesAttribute(
    ): Awaitable<void> {
        $queueFake = new MailableQueuedTestDispatcher();
        $mailer = self::mailer($queueFake);
        $mailable = new MailableQueuedTestQueueableStub();
        $mailable->delay = 60;
        self::assertCount(0, $queueFake->pushed);
        await $mailer->send($mailable);
        self::assertPushedOn($queueFake, null);

        $pushedJob = $queueFake->pushed[0];
        self::assertEquals(60, $pushedJob->entry['delay'] ?? null);
    }

    public async function testQueueSetsBackedEnumQueueOnMailable(
    ): Awaitable<void> {
        $queueFake = new MailableQueuedTestDispatcher();
        $mailer = self::mailer($queueFake);

        await $mailer->queue(
            new MailableQueuedTestQueueableStub(),
            MailableQueuedTestQueue::Emails,
        );

        self::assertPushedOn($queueFake, 'emails');
    }

    public async function testLaterSetsQueueOnMailable(): Awaitable<void> {
        $queueFake = new MailableQueuedTestDispatcher();
        $mailer = self::mailer($queueFake);

        $mailable = new MailableQueuedTestQueueableStub();
        await $mailer->later(60, $mailable, 'emails');

        self::assertTrue(C\any(
            $queueFake->pushed,
            $job ==> $job->queue === 'emails' &&
                ($job->entry['delay'] ?? null) === 60,
        ));
    }

    public async function testLaterWithoutQueueUsesDefault(): Awaitable<void> {
        $queueFake = new MailableQueuedTestDispatcher();
        $mailer = self::mailer($queueFake);

        $mailable = new MailableQueuedTestQueueableStub();
        await $mailer->later(60, $mailable);

        self::assertTrue(
            C\any($queueFake->pushed, $job ==> $job->queue === null),
        );
    }

    public async function testQueuedMailableRespectsQueueAndConnectionAttributes(
    ): Awaitable<void> {
        $queueFake = new MailableQueuedTestDispatcher();
        $mailer = self::mailer($queueFake);
        await $mailer->send(
            new MailableQueuedTestStubWithQueueAndConnectionAttributes(),
        );
        self::assertPushedOn($queueFake, 'mail-queue');
        self::assertSame('redis', $queueFake->pushed[0]->connection);
    }

    public function testQueuedMailableRespectsDeleteWhenMissingModelsAndFailOnTimeoutAttributes(
    ): void {
        $job = new SendQueuedMailable(
            new MailableQueuedTestStubWithFailureAttributes(),
        );
        self::assertTrue($job->deleteWhenMissingModels);
        self::assertTrue($job->failOnTimeout);
        self::assertSame(3, $job->tries);
        self::assertSame(20, $job->timeout);
        self::assertSame(vec[5, 10], $job->backoff());
    }

    public function testQueuedMailableRespectsCountCrashesAsExceptions(): void {
        self::assertTrue(
            (
                new SendQueuedMailable(
                    new MailableQueuedTestStubWithCountCrashesAttribute(),
                )
            )->countCrashesAsExceptions,
        );
        self::assertFalse(
            (new SendQueuedMailable(new MailableQueuedTestQueueableStub()))
                ->countCrashesAsExceptions,
        );
    }

    private static function mailer(QueueingDispatcher $queue): Mailer {
        return (new Mailer('smtp', new ArrayTransport()))->setQueue($queue);
    }

    // QueueFake's assertPushedOn for the SendQueuedMailable job.
    private static function assertPushedOn(
        MailableQueuedTestDispatcher $queueFake,
        ?string $queue,
    ): void {
        self::assertCount(1, $queueFake->pushed);
        $command = $queueFake->pushed[0];
        self::assertSame(SendQueuedMailable::JOB, $command->entry['name']);
        self::assertSame($queue, $command->queue);
    }

    // The job a pushed command carries, opened from its encrypted payload.
    private static function job(QueuedCommand $command): SendQueuedMailable {
        $opened = (
            new \Hacklar\QueuedDelivery(
                SendQueuedMailable::JOB,
                () ==> \Illuminate\Container\Container::getInstance()
                    ->get<\Illuminate\Encryption\Encrypter>(),
            )
        )->open($command->entry['payload']);
        return SendQueuedMailable::fromPayload($opened['payload']);
    }
}

// Stands in for QueueFake: records the commands queued on it.
final class MailableQueuedTestDispatcher implements QueueingDispatcher {

    public function chain(
        vec<\Illuminate\Bus\Chainable> $jobs = vec[],
    ): \Illuminate\Foundation\Bus\PendingChain {
        return new \Illuminate\Foundation\Bus\PendingChain(
            \HH\Lib\C\first($jobs),
            \HH\Lib\Vec\drop($jobs, 1),
            $this,
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pipeThrough(
        vec<\HackCompat\Bus\CommandPipe> $_pipes,
    ): this {
        return $this;
    }

    public vec<QueuedCommand> $pushed = vec[];

    public async function dispatch<T>(
        Command<T> $command,
    ): Awaitable<DispatchResult<T>> {
        if ($command is QueuedCommand)
            return shape('job_id' => await $this->dispatchToQueue($command));
        return shape('result' => await $command());
    }

    public async function dispatchSync<T>(
        Command<T> $command,
        ?\Hacklar\Transaction $_transaction = null,
    ): Awaitable<?T> {
        if ($command is QueuedCommand) {
            await $this->dispatchToQueue($command);
            return null;
        }
        return await $command();
    }

    public function dispatchNow<T>(
        (function(): Awaitable<T>) $command,
    ): Awaitable<T> {
        return $command();
    }

    public async function dispatchAfterResponse<T>(
        Command<T> $command,
    ): Awaitable<void> {
        await $this->dispatch($command);
    }

    public async function findBatch(
        string $_batchId,
    ): Awaitable<?\Illuminate\Bus\Batch> {
        return null;
    }

    public function batch(
        vec<\Illuminate\Bus\BatchJob> $jobs,
    ): \Illuminate\Bus\PendingBatch {
        return new \Illuminate\Bus\PendingBatch(
            \Illuminate\Container\Container::getInstance(),
            $jobs,
        );
    }

    public async function dispatchToQueue(
        QueuedCommand $command,
    ): Awaitable<string> {
        $this->pushed[] = $command;
        return (string)C\count($this->pushed);
    }
}

final class MailableQueuedTestQueueableStub
    extends Mailable
    implements ShouldQueue {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this
            ->subject('lorem ipsum')
            ->html('foo bar baz')
            ->to('foo@example.tld');
    }
}

<<
    \Illuminate\Queue\Attributes\Queue('mail-queue'),
    \Illuminate\Queue\Attributes\Connection('redis'),
>>
final class MailableQueuedTestStubWithQueueAndConnectionAttributes
    extends Mailable
    implements ShouldQueue {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->subject('lorem ipsum')->html('foo bar')->to('foo@example.tld');
    }
}

<<
    \Illuminate\Queue\Attributes\DeleteWhenMissingModels,
    \Illuminate\Queue\Attributes\FailOnTimeout,
    \Illuminate\Queue\Attributes\Tries(3),
    \Illuminate\Queue\Attributes\Timeout(20),
    \Illuminate\Queue\Attributes\Backoff(5, 10),
>>
final class MailableQueuedTestStubWithFailureAttributes
    extends Mailable
    implements ShouldQueue {}

<<\Illuminate\Queue\Attributes\CountCrashesAsExceptions>>
final class MailableQueuedTestStubWithCountCrashesAttribute
    extends Mailable
    implements ShouldQueue {}

<<__EntryPoint>>
async function laravel_mail_mailable_queued_test(): Awaitable<void> {
    await (new MailableQueuedTest())->run();
}
