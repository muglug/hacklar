namespace Illuminate\Contracts\Auth;

interface CanResetPassword {
    // The e-mail address where password reset links are sent.
    public function getEmailForPasswordReset(): string;

    // Send the password reset notification.
    public function sendPasswordResetNotification(
        string $token,
    ): Awaitable<void>;
}
