namespace Hacklar\Test\Laravel\Support;

use type HackCompat\Notifications\NotifiableEntity;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Translation\HasLocalePreference;
use type Illuminate\Notifications\{
    AnonymousNotifiable,
    Notification,
    RoutesNotifications,
};
use type Illuminate\Support\Testing\Fakes\NotificationFake;

/**
 * Port of laravel/framework tests/Support/SupportTestingNotificationFakeTest.php.
 *
 * Notifications are named by class, so the closure forms that take the
 * class from the closure's parameter type are given the class and a
 * filter, which receives the notification and its channels. User stubs
 * use RoutesNotifications instead of extending the Auth User model.
 * Sending is awaited, and failed assertions throw invariant violations.
 * Left out: testAssertSentToWithArrayOfProperties (property matching by
 * reflection), testAssertSentToFailsForEmptyCollection (notifiables are a
 * vec), testAssertSentToWhenNotifiableHasShouldSendWhenViaIsString (via()
 * returns a vec) and testAssertItCanSerializeAndRestoreNotifications
 * (notifications are not serialized).
 */
final class SupportTestingNotificationFakeTest extends TestCase {
    private NotificationFake $fake;
    private NotificationStub $notification;
    private UserStub $user;

    public function __construct() {
        $this->fake = new NotificationFake();
        $this->notification = new NotificationStub();
        $this->user = new UserStub();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->fake = new NotificationFake();
        $this->notification = new NotificationStub();
        $this->user = new UserStub();
    }

    public async function testAssertSentTo(): Awaitable<void> {
        self::assertThrows(
            \HH\InvariantException::class,
            () ==>
                $this->fake->assertSentTo($this->user, NotificationStub::class),
            'The expected ['.
            nameof NotificationStub.
            '] notification was not sent.',
        );

        await $this->fake->send($this->user, new NotificationStub());

        $this->fake->assertSentTo($this->user, NotificationStub::class);
    }

    public async function testAssertSentToClosure(): Awaitable<void> {
        await $this->fake->send($this->user, new NotificationStub());

        $this->fake->assertSentTo(
            $this->user,
            NotificationStub::class,
            ($_notification, $_channels) ==> true,
        );
    }

    public async function testAssertSentOnDemand(): Awaitable<void> {
        await $this->fake
            ->send(new AnonymousNotifiable(), new NotificationStub());

        $this->fake->assertSentOnDemand(NotificationStub::class);
    }

    public async function testAssertSentOnDemandClosure(): Awaitable<void> {
        await $this->fake
            ->send(new AnonymousNotifiable(), new NotificationStub());

        $this->fake->assertSentOnDemand(
            NotificationStub::class,
            ($_notification, $_channels) ==> true,
        );
    }

    public async function testAssertNotSentTo(): Awaitable<void> {
        $this->fake->assertNotSentTo($this->user, NotificationStub::class);

        await $this->fake->send($this->user, new NotificationStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake
                ->assertNotSentTo($this->user, NotificationStub::class),
            'The unexpected ['.
            nameof NotificationStub.
            '] notification was sent.',
        );
    }

    public async function testAssertNotSentToClosure(): Awaitable<void> {
        await $this->fake->send($this->user, new NotificationStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNotSentTo(
                $this->user,
                NotificationStub::class,
                ($_notification, $_channels) ==> true,
            ),
            'The unexpected ['.
            nameof NotificationStub.
            '] notification was sent.',
        );
    }

    public async function testAssertNothingSent(): Awaitable<void> {
        $this->fake->assertNothingSent();

        await $this->fake->send($this->user, new NotificationStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingSent(),
            "The following notifications were sent unexpectedly:\n\n- ".
            nameof NotificationStub.
            "\n",
        );
    }

    public async function testAssertNothingSentTo(): Awaitable<void> {
        $this->fake->assertNothingSentTo($this->user);

        await $this->fake->send($this->user, new NotificationStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertNothingSentTo($this->user),
            'Notifications were sent unexpectedly.',
        );
    }

    public function testAssertSentToFailsForEmptyArray(): void {
        self::assertThrows(
            \Exception::class,
            () ==> $this->fake->assertSentTo(vec[], NotificationStub::class),
        );
    }

    public async function testResettingNotificationId(): Awaitable<void> {
        await $this->fake->send($this->user, $this->notification);

        $id = $this->notification->id;

        await $this->fake->send($this->user, $this->notification);

        self::assertSame($id, $this->notification->id);

        $this->notification->id = null;

        await $this->fake->send($this->user, $this->notification);

        self::assertNotNull($this->notification->id);
        self::assertNotSame($id, $this->notification->id);
    }

    public async function testAssertSentTimes(): Awaitable<void> {
        $this->fake->assertSentTimes(NotificationStub::class, 0);

        await $this->fake->send($this->user, new NotificationStub());

        await $this->fake->send($this->user, new NotificationStub());

        await $this->fake->send(new UserStub(), new NotificationStub());

        $this->fake->assertSentTimes(NotificationStub::class, 3);
    }

    public async function testAssertSentToTimes(): Awaitable<void> {
        $this->fake->assertSentToTimes($this->user, NotificationStub::class, 0);

        await $this->fake->send($this->user, new NotificationStub());

        await $this->fake->send($this->user, new NotificationStub());

        await $this->fake->send($this->user, new NotificationStub());

        $this->fake->assertSentToTimes($this->user, NotificationStub::class, 3);
    }

    public async function testAssertSentOnDemandTimes(): Awaitable<void> {
        $this->fake->assertSentOnDemandTimes(NotificationStub::class, 0);

        await $this->fake
            ->send(new AnonymousNotifiable(), new NotificationStub());

        await $this->fake
            ->send(new AnonymousNotifiable(), new NotificationStub());

        await $this->fake
            ->send(new AnonymousNotifiable(), new NotificationStub());

        $this->fake->assertSentOnDemandTimes(NotificationStub::class, 3);
    }

    public async function testAssertSentToOnce(): Awaitable<void> {
        await $this->fake->send($this->user, new NotificationStub());

        $this->fake->assertSentToOnce($this->user, NotificationStub::class);

        await $this->fake->send($this->user, new NotificationStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake
                ->assertSentToOnce($this->user, NotificationStub::class),
            'Expected ['.
            nameof NotificationStub.
            '] to be sent 1 times, but was sent 2 times.',
        );
    }

    public async function testAssertSentOnDemandOnce(): Awaitable<void> {
        await $this->fake
            ->send(new AnonymousNotifiable(), new NotificationStub());

        $this->fake->assertSentOnDemandOnce(NotificationStub::class);

        await $this->fake
            ->send(new AnonymousNotifiable(), new NotificationStub());

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $this->fake->assertSentOnDemandOnce(NotificationStub::class),
            'Expected ['.
            nameof NotificationStub.
            '] to be sent 1 times, but was sent 2 times.',
        );
    }

    public async function testAssertSentToWhenNotifiableHasPreferredLocale(
    ): Awaitable<void> {
        $user = new LocalizedUserStub();

        await $this->fake->send($user, new NotificationStub());

        self::assertSame('au', $this->fake->sentNotifications()[0]['locale']);
        self::assertSame($user, $this->fake
            ->sentNotifications()[0]['notifiable']);
    }

    public async function testAssertSentToWhenNotifiableHasFalsyShouldSend(
    ): Awaitable<void> {
        $user = new LocalizedUserStub();

        await $this->fake
            ->send($user, new NotificationWithFalsyShouldSendStub());

        $this->fake->assertNotSentTo(
            $user,
            NotificationWithFalsyShouldSendStub::class,
        );
    }

    public function testConditionableTraitMethods(): void {
        self::assertNull($this->fake->locale);
        $this->fake->when(true, ($fake, $_) ==> $fake->locale('en_US'));
        self::assertSame('en_US', $this->fake->locale);
        $this->fake->unless(false, ($fake, $_) ==> $fake->locale('en_AU'));
        self::assertSame('en_AU', $this->fake->locale);
    }
}

/* HAKANA_IGNORE[MissingFinalOrAbstract] Extended by the test's other stubs. */
class NotificationStub extends Notification {
    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return vec['mail'];
    }
}

final class NotificationWithFalsyShouldSendStub extends NotificationStub {
    <<__Override>>
    public function shouldSend(
        NotifiableEntity $_notifiable,
        string $_channel,
    ): bool {
        return false;
    }
}

final class UserStub implements NotifiableEntity {
    use RoutesNotifications;
}

final class LocalizedUserStub implements NotifiableEntity, HasLocalePreference {
    use RoutesNotifications;

    public function preferredLocale(): ?string {
        return 'au';
    }
}

<<__EntryPoint>>
async function laravel_support_testing_notification_fake_test(
): Awaitable<void> {
    await (new SupportTestingNotificationFakeTest())->run();
}
