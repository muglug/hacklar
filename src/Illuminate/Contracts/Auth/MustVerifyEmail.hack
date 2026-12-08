namespace Illuminate\Contracts\Auth;

interface MustVerifyEmail {
    // Whether the user has verified their email address.
    public function hasVerifiedEmail(): bool;

    // Mark the given user's email as verified.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function markEmailAsVerified(): Awaitable<bool>;

    // Mark the given user's email as unverified.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function markEmailAsUnverified(): Awaitable<bool>;

    // Send the email verification notification.
    public function sendEmailVerificationNotification(): Awaitable<void>;

    // The email address that should be used for verification.
    public function getEmailForVerification(): string;
}
