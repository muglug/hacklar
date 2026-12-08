namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Events\Registered;
use type Illuminate\Auth\Listeners\SendEmailVerificationNotification;
use type Illuminate\Contracts\Auth\MustVerifyEmail;

/**
 * Port of laravel/framework
 * tests/Auth/AuthListenersSendEmailVerificationNotificationHandleFunctionTest.php.
 *
 * The anonymous users are named classes, and the listener is awaited.
 */
final class AuthListenersSendEmailVerificationNotificationHandleFunctionTest
    extends TestCase {
    public async function testWillExecuted(): Awaitable<void> {
        $user = new VerificationListenerTestUser();
        await (new SendEmailVerificationNotification())
            ->handle(new Registered($user));

        self::assertTrue($user->notificationSent);
    }

    public async function testUserIsNotInstanceOfMustVerifyEmail(
    ): Awaitable<void> {
        // Has the verification methods but doesn't implement MustVerifyEmail.
        $user = new VerificationListenerTestPlainUser();
        await (new SendEmailVerificationNotification())
            ->handle(new Registered($user));

        self::assertFalse($user->notificationSent);
    }

    public async function testHasVerifiedEmailAsTrue(): Awaitable<void> {
        $user = new VerificationListenerTestUser();
        $user->verified = true;
        await (new SendEmailVerificationNotification())
            ->handle(new Registered($user));

        self::assertFalse($user->notificationSent);
    }
}

final class VerificationListenerTestUser implements MustVerifyEmail {
    public bool $verified = false;
    public bool $notificationSent = false;

    public function hasVerifiedEmail(): bool {
        return $this->verified;
    }

    public async function markEmailAsVerified(): Awaitable<bool> {
        $this->verified = true;
        return true;
    }

    public async function markEmailAsUnverified(): Awaitable<bool> {
        $this->verified = false;
        return true;
    }

    public async function sendEmailVerificationNotification(): Awaitable<void> {
        $this->notificationSent = true;
    }

    public function getEmailForVerification(): string {
        return 'test@example.com';
    }
}

final class VerificationListenerTestPlainUser {
    public bool $notificationSent = false;

    public function hasVerifiedEmail(): bool {
        return false;
    }

    public function sendEmailVerificationNotification(): void {
        $this->notificationSent = true;
    }
}

<<__EntryPoint>>
async function laravel_auth_listeners_send_email_verification_notification_handle_function_test(
): Awaitable<void> {
    await (
        new AuthListenersSendEmailVerificationNotificationHandleFunctionTest()
    )
        ->run();
}
