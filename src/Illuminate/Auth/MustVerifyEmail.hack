namespace Illuminate\Auth;

use type HackCompat\Notifications\NotifiableEntity;

/**
 * Laravel's MustVerifyEmail trait. Laravel reads and writes
 * $this->email_verified_at and $this->email and saves with forceFill();
 * a Hack trait cannot reach properties it does not declare, and models
 * fill typed shapes, so the using class implements hasVerifiedEmail(),
 * markEmailAsVerified(), markEmailAsUnverified() and
 * getEmailForVerification(). The notification is sent through the
 * container's notification dispatcher, as RoutesNotifications::notify()
 * does.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait MustVerifyEmail implements \Illuminate\Contracts\Auth\MustVerifyEmail {
    require implements NotifiableEntity;

    abstract public function hasVerifiedEmail(): bool;
    abstract public function markEmailAsVerified(): Awaitable<bool>;
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    abstract public function markEmailAsUnverified(): Awaitable<bool>;
    abstract public function getEmailForVerification(): string;

    public async function sendEmailVerificationNotification(): Awaitable<void> {
        await \Illuminate\Container\Container::getInstance()
            ->get<\Illuminate\Contracts\Notifications\Dispatcher>()
            ->send($this, new \Illuminate\Auth\Notifications\VerifyEmail());
    }
}
