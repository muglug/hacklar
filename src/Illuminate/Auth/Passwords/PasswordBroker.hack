namespace Illuminate\Auth\Passwords;

use namespace HH\Lib\Dict;
use type Illuminate\Auth\Events\PasswordResetLinkSent;
use type Illuminate\Contracts\Auth\{CanResetPassword, UserProvider};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Timebox;

/**
 * Laravel's PasswordBroker. The user type is a type parameter, so the
 * provider's users always implement CanResetPassword and getUser() never
 * throws UnexpectedValueException. The callbacks are async: the
 * sendResetLink callback may return a status, and reset's callback stores
 * the new password.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's broker. */
class PasswordBroker<TUser as CanResetPassword>
    implements \Illuminate\Contracts\Auth\PasswordBroker<TUser> {
    protected Timebox $timebox;

    public function __construct(
        protected TokenRepositoryInterface $tokens,
        protected UserProvider<TUser> $users,
        protected ?Dispatcher<PasswordResetLinkSent<TUser>> $events = null,
        ?Timebox $timebox = null,
        protected int $timeboxDuration = 200000,
    ) {
        $this->timebox = $timebox ?? new Timebox();
    }

    public function sendResetLink(
        dict<string, string> $credentials,
        ?(function(TUser, string): Awaitable<?string>) $callback = null,
    ): Awaitable<string> {
        return $this->timebox->call(
            async $_timebox ==> {
                $user = await $this->getUser($credentials);
                if ($user is null) return static::INVALID_USER;
                if (await $this->tokens->recentlyCreatedToken($user))
                    return static::RESET_THROTTLED;
                $token = await $this->tokens->create($user);
                if ($callback is nonnull)
                    return (await $callback($user, $token)) ??
                        static::RESET_LINK_SENT;
                await $user->sendPasswordResetNotification($token);
                await $this->events
                    ?->dispatch(new PasswordResetLinkSent($user));
                return static::RESET_LINK_SENT;
            },
            $this->timeboxDuration,
        );
    }

    public function reset(
        dict<string, string> $credentials,
        (function(TUser, string): Awaitable<void>) $callback,
    ): Awaitable<string> {
        return $this->timebox->call(
            async $timebox ==> {
                list($user, $status) = await $this->validateReset($credentials);
                if ($user is null) return $status;
                await $callback($user, $credentials['password'] ?? '');
                await $this->tokens->delete($user);
                $timebox->returnEarly();
                return static::PASSWORD_RESET;
            },
            $this->timeboxDuration,
        );
    }

    // The user for the reset, or null and the failure status. Laravel
    // returns either from one value.
    protected async function validateReset(
        dict<string, string> $credentials,
    ): Awaitable<(?TUser, string)> {
        $user = await $this->getUser($credentials);
        if ($user is null) return tuple(null, static::INVALID_USER);
        if (!await $this->tokens->exists($user, $credentials['token'] ?? ''))
            return tuple(null, static::INVALID_TOKEN);
        return tuple($user, static::PASSWORD_RESET);
    }

    // The user for the given credentials, without the token.
    public function getUser(
        dict<string, string> $credentials,
    ): Awaitable<?TUser> {
        return $this->users->retrieveByCredentials(
            Dict\filter_keys($credentials, $key ==> $key !== 'token'),
        );
    }

    // Create a new password reset token for the given user.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function createToken(CanResetPassword $user): Awaitable<string> {
        return $this->tokens->create($user);
    }

    // Delete password reset tokens of the given user.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function deleteToken(CanResetPassword $user): Awaitable<void> {
        return $this->tokens->delete($user);
    }

    // Whether the given password reset token is valid.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function tokenExists(
        CanResetPassword $user,
        string $token,
    ): Awaitable<bool> {
        return $this->tokens->exists($user, $token);
    }

    // The password reset token repository implementation.
    public function getRepository(): TokenRepositoryInterface {
        return $this->tokens;
    }

    // The timebox instance used by the broker.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getTimebox(): Timebox {
        return $this->timebox;
    }
}
