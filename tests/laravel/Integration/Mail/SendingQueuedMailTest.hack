namespace Hacklar\Test\Laravel\Integration\Mail;

use type Hacklar\Test\Laravel\Mail\MailableQueuedTestDispatcher;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Queue\ShouldQueue;
use type Illuminate\Mail\{Mailable, Mailer, SendQueuedMailable};
use type Illuminate\Mail\Transport\ArrayTransport;

/**
 * Port of laravel/framework tests/Integration/Mail/SendingQueuedMailTest.php.
 *
 * The mailer queues through the bus dispatcher, so Queue::fake() becomes
 * MailableQueuedTestDispatcher (from MailableQueuedTest), which records the
 * QueuedCommand each queued mailable dispatches. Laravel's Carbon delay is
 * a number of seconds, which the job's queue entry carries. The job
 * snapshot is sealed with the global container's Encrypter, which setUp
 * binds.
 *
 * Left out:
 * - the middleware half of testMailIsSentWithDefaultLocale: job
 *   middleware (RateLimited) is not ported to SendQueuedMailable; the case
 *   checks that the mailable is pushed as a SendQueuedMailable job.
 * - testMailIsSentWhenRoutingQueue, testMailIsSentWhenForwardingQueue:
 *   Queue::route() and Queue::forward() route jobs pushed through the
 *   queue manager; the mailer queues through the bus dispatcher.
 */
final class SendingQueuedMailTest extends TestCase {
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

    private static function mailer(
        MailableQueuedTestDispatcher $queue,
    ): Mailer {
        return (new Mailer('array', new ArrayTransport()))->setQueue($queue);
    }

    public async function testMailIsSentWithDefaultLocale(): Awaitable<void> {
        $queue = new MailableQueuedTestDispatcher();

        await self::mailer($queue)
            ->to('test@mail.com')
            ->queue(new SendingQueuedMailTestMail());

        self::assertCount(1, $queue->pushed);
        self::assertSame(
            SendQueuedMailable::JOB,
            $queue->pushed[0]->entry['name'],
        );
    }

    public async function testMailIsSentWithDelay(): Awaitable<void> {
        $queue = new MailableQueuedTestDispatcher();
        $delay = 10 * 60;

        await self::mailer($queue)
            ->to('test@mail.com')
            ->later($delay, new SendingQueuedMailTestMail());

        self::assertCount(1, $queue->pushed);
        self::assertSame(
            SendQueuedMailable::JOB,
            $queue->pushed[0]->entry['name'],
        );
        self::assertSame($delay, $queue->pushed[0]->entry['delay'] ?? null);
    }
}

final class SendingQueuedMailTestMail extends Mailable implements ShouldQueue {
    <<__Override>>
    protected async function build(): Awaitable<void> {
        $this->html('view');
    }
}

<<__EntryPoint>>
async function laravel_integration_mail_sending_queued_mail_test(
): Awaitable<void> {
    await (new SendingQueuedMailTest())->run();
}
