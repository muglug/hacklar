namespace Illuminate\Auth\Passwords;

use type HackCompat\Notifications\NotifiableEntity;

/**
 * Laravel's CanResetPassword trait. Laravel reads the address from
 * $this->email; a Hack trait cannot read a property it does not declare,
 * so the using class implements getEmailForPasswordReset(). The
 * notification is sent through the container's notification dispatcher,
 * as RoutesNotifications::notify() does.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait CanResetPassword implements \Illuminate\Contracts\Auth\CanResetPassword {
    require implements NotifiableEntity;

    abstract public function getEmailForPasswordReset(): string;

    public async function sendPasswordResetNotification(
        string $token,
    ): Awaitable<void> {
        await \Illuminate\Container\Container::getInstance()
            ->get<\Illuminate\Contracts\Notifications\Dispatcher>()
            ->send(
                $this,
                new \Illuminate\Auth\Notifications\ResetPassword($token),
            );
    }
}
