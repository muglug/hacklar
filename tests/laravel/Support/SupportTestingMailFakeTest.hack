namespace Hacklar\Test\Laravel\Support;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Mail\Mailable;
use type Illuminate\Support\Testing\Fakes\MailFake;

/**
 * Port of laravel/framework tests/Support/SupportTestingMailFakeTest.php.
 *
 * Hack-forced differences: mailables are picked by class name, as
 * classname<Mailable>; the closure-only forms (testAssertNotSentWithClosure,
 * testAssertQueuedWithClosure, testAssertSentWithClosure) take the class
 * with the closure, as Hack cannot reflect a closure's parameter type.
 * plain() takes a view callback where Laravel takes a view name. Sending
 * is awaited, and failed assertions throw invariant violations.
 * Left out: testMissingMethodsAreForwarded (__call), testAssertMailer,
 * testDriverMethod, testQueueSetsQueueOnMailable and
 * testLaterSetsQueueOnMailable (they build a configured MailManager with
 * mailers), testAssertSentWhenRecipientHasPreferredLocale, testAssertTo,
 * testAssertCc and testAssertBcc (recipient objects and Mailable
 * assertions covered in tests/laravel/Mail).
 */
final class SupportTestingMailFakeTest extends TestCase {
    private MailFake $fake;

    public function __construct() {
        $this->fake = new MailFake();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->fake = new MailFake();
    }

    public async function testAssertSent(): Awaitable<void> {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertSent(MailFakeMailableStub::class),
            'The expected ['.
            nameof MailFakeMailableStub.
            '] mailable was not sent.',
        );

        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());

        $this->fake->assertSent(MailFakeMailableStub::class);
    }

    public async function testAssertSentTo(): Awaitable<void> {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake
                ->assertSent(MailFakeMailableStub::class, 'taylor@laravel.com'),
            'The expected ['.
            nameof MailFakeMailableStub.
            '] mailable was not sent to address [taylor@laravel.com].',
        );

        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());

        $this->fake
            ->assertSent(MailFakeMailableStub::class, 'taylor@laravel.com');
    }

    public async function testAssertNotSent(): Awaitable<void> {
        $this->fake->assertNotSent(MailFakeMailableStub::class);

        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNotSent(MailFakeMailableStub::class),
            'The unexpected ['.
            nameof MailFakeMailableStub.
            '] mailable was sent.',
        );
    }

    public async function testAssertNotSentWithClosure(): Awaitable<void> {
        $callback = (Mailable $mail) ==> $mail->hasTo('taylor@laravel.com');

        $this->fake->assertNotSent(MailFakeMailableStub::class, $callback);

        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake
                ->assertNotSent(MailFakeMailableStub::class, $callback),
        );
    }

    public async function testAssertSentTimes(): Awaitable<void> {
        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());
        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertSent(MailFakeMailableStub::class, 1),
            'The expected ['.
            nameof MailFakeMailableStub.
            '] mailable was sent 2 times instead of 1 time.',
        );

        $this->fake->assertSent(MailFakeMailableStub::class, 2);
    }

    public async function testAssertSentCount(): Awaitable<void> {
        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());
        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertSentCount(1),
            'The total number of mailables sent was 2 instead of 1.',
        );

        $this->fake->assertSentCount(2);
    }

    public async function testAssertQueued(): Awaitable<void> {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertQueued(MailFakeMailableStub::class),
            'The expected ['.
            nameof MailFakeMailableStub.
            '] mailable was not queued.',
        );

        await $this->fake
            ->to('taylor@laravel.com')
            ->queue(new MailFakeMailableStub());

        $this->fake->assertQueued(MailFakeMailableStub::class);
    }

    public async function testAssertQueuedTimes(): Awaitable<void> {
        await $this->fake
            ->to('taylor@laravel.com')
            ->queue(new MailFakeMailableStub());
        await $this->fake
            ->to('taylor@laravel.com')
            ->queue(new MailFakeMailableStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertQueued(MailFakeMailableStub::class, 1),
            'The expected ['.
            nameof MailFakeMailableStub.
            '] mailable was queued 2 times instead of 1 time.',
        );

        $this->fake->assertQueued(MailFakeMailableStub::class, 2);
    }

    public async function testAssertQueuedWithClosure(): Awaitable<void> {
        $user = 'taylor@laravel.com';
        await $this->fake->to($user)->queue(new MailFakeMailableStub());

        $this->fake->assertQueued(
            MailFakeMailableStub::class,
            $mail ==> $mail->hasTo($user),
        );
    }

    public async function testAssertSentWithClosure(): Awaitable<void> {
        $user = 'taylor@laravel.com';
        await $this->fake->to($user)->send(new MailFakeMailableStub());

        $this->fake->assertSent(
            MailFakeMailableStub::class,
            $mail ==> $mail->hasTo($user),
        );
    }

    public async function testSendQueuesAMailableThatShouldBeQueued(
    ): Awaitable<void> {
        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeQueueableMailableStub());

        $this->fake->assertQueued(MailFakeQueueableMailableStub::class);

        self::assertThrows(
            \HH\InvariantException::class,
            () ==>
                $this->fake->assertSent(MailFakeQueueableMailableStub::class),
        );
    }

    public async function testAssertNothingSent(): Awaitable<void> {
        $this->fake->assertNothingSent();

        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingSent(),
        );
    }

    public async function testAssertNothingQueued(): Awaitable<void> {
        $this->fake->assertNothingQueued();

        await $this->fake
            ->to('taylor@laravel.com')
            ->queue(new MailFakeMailableStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingQueued(),
        );
    }

    public async function testRawHtmlAndPlainMessagesAreNotSent(
    ): Awaitable<void> {
        await $this->fake->raw('Hello', $message ==> {
            $message->to('taylor@laravel.com');
        });
        await $this->fake->html('<p>Hello</p>', $message ==> {
            $message->to('taylor@laravel.com');
        });
        await $this->fake->plain(
            async $_ ==> 'Hello',
            dict[],
            $message ==> {
                $message->to('taylor@laravel.com');
            },
        );

        $this->fake->assertNothingOutgoing();
    }

    public async function testAssertOutgoingCount(): Awaitable<void> {
        $this->fake->assertNothingOutgoing();

        await $this->fake
            ->to('taylor@laravel.com')
            ->queue(new MailFakeMailableStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertOutgoingCount(2),
            'The total number of outgoing mailables was 1 instead of 2.',
        );

        await $this->fake
            ->to('taylor@laravel.com')
            ->send(new MailFakeMailableStub());

        $this->fake->assertOutgoingCount(2);
    }
}

final class MailFakeMailableStub extends Mailable {}

final class MailFakeQueueableMailableStub
    extends Mailable
    implements \Illuminate\Contracts\Queue\ShouldQueue {}

<<__EntryPoint>>
async function laravel_support_testing_mail_fake_test(): Awaitable<void> {
    await (new SupportTestingMailFakeTest())->run();
}
