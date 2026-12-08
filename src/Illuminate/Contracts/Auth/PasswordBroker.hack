namespace Illuminate\Contracts\Auth;

/**
 * Laravel's password broker contract. The user type is a type parameter,
 * and the callbacks are typed: sendResetLink's callback may return a
 * status to use instead of RESET_LINK_SENT.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel API. */
interface PasswordBroker<TUser as CanResetPassword> {
    // Constant representing a successfully sent reminder.
    const string RESET_LINK_SENT = 'passwords.sent';

    // Constant representing a successfully reset password.
    const string PASSWORD_RESET = 'passwords.reset';

    // Constant representing the user not found response.
    const string INVALID_USER = 'passwords.user';

    // Constant representing an invalid token.
    const string INVALID_TOKEN = 'passwords.token';

    // Constant representing a throttled reset attempt.
    const string RESET_THROTTLED = 'passwords.throttled';

    // Send a password reset link to a user.
    public function sendResetLink(
        dict<string, string> $credentials,
        ?(function(TUser, string): Awaitable<?string>) $callback = null,
    ): Awaitable<string>;

    // Reset the password for the given token.
    public function reset(
        dict<string, string> $credentials,
        (function(TUser, string): Awaitable<void>) $callback,
    ): Awaitable<string>;
}
