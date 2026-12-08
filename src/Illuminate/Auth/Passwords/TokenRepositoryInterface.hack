namespace Illuminate\Auth\Passwords;

use type Illuminate\Contracts\Auth\CanResetPassword;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's token repository contract. */
interface TokenRepositoryInterface {
    // Create a new token.
    public function create(CanResetPassword $user): Awaitable<string>;

    // Whether a token record exists and is valid.
    public function exists(
        CanResetPassword $user,
        string $token,
    ): Awaitable<bool>;

    // Whether the given user recently created a password reset token.
    public function recentlyCreatedToken(
        CanResetPassword $user,
    ): Awaitable<bool>;

    // Delete a token record.
    public function delete(CanResetPassword $user): Awaitable<void>;

    // Delete expired tokens.
    public function deleteExpired(): Awaitable<void>;
}
