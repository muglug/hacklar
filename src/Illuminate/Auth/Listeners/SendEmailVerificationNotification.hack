namespace Illuminate\Auth\Listeners;

use type Illuminate\Auth\Events\Registered;
use type Illuminate\Contracts\Auth\MustVerifyEmail;

final class SendEmailVerificationNotification {
    // Handle the event.
    public async function handle<TUser as nonnull>(
        Registered<TUser> $event,
    ): Awaitable<void> {
        $user = $event->user;
        if ($user is MustVerifyEmail && !$user->hasVerifiedEmail())
            await $user->sendEmailVerificationNotification();
    }
}
