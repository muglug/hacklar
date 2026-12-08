namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Passwords\{PasswordBroker, TokenRepositoryInterface};
use type Illuminate\Contracts\Auth\{
    CanResetPassword,
    PasswordBroker as PasswordBrokerContract,
    UserProvider,
};

/**
 * Port of laravel/framework tests/Auth/AuthPasswordBrokerTest.php.
 *
 * Laravel's test doubles the token repository and user provider with
 * JMac\Testing\Double; here hand-written fakes record their calls and
 * return the configured values. Sleep::fake() becomes a Timebox whose
 * wait returns at once. Broker calls are async, so each is awaited.
 *
 * Left out:
 * - testGetUserThrowsExceptionIfUserDoesntImplementCanResetPassword: the
 *   broker's user type parameter requires CanResetPassword, so the
 *   provider cannot return another value.
 */
final class AuthPasswordBrokerTest extends TestCase {
    public async function testIfUserIsNotFoundErrorRedirectIsReturned(
    ): Awaitable<void> {
        list($broker, $tokens, $users) = self::getBroker();
        $users->user = null;

        self::assertSame(
            PasswordBrokerContract::INVALID_USER,
            await $broker->sendResetLink(dict['email' => 'credentials']),
        );
        self::assertSame(
            vec[dict['email' => 'credentials']],
            $users->credentials,
        );
        self::assertSame(vec[], $tokens->calls);
    }

    public async function testIfTokenIsRecentlyCreated(): Awaitable<void> {
        list($broker, $tokens, $users) = self::getBroker();
        $user = new PasswordBrokerTestUser();
        $users->user = $user;
        $tokens->recent = true;

        self::assertSame(
            PasswordBrokerContract::RESET_THROTTLED,
            await $broker->sendResetLink(dict['email' => 'foo']),
        );
        self::assertSame(vec['recentlyCreatedToken'], $tokens->calls);
    }

    public async function testUserIsRetrievedByCredentials(): Awaitable<void> {
        list($broker, $_, $users) = self::getBroker();
        $user = new PasswordBrokerTestUser();
        $users->user = $user;

        self::assertSame($user, await $broker->getUser(dict['email' => 'foo']));
        self::assertSame(vec[dict['email' => 'foo']], $users->credentials);
    }

    public async function testBrokerCreatesTokenAndRedirectsWithoutError(
    ): Awaitable<void> {
        list($broker, $tokens, $users) = self::getBroker();
        $user = new PasswordBrokerTestUser();
        $users->user = $user;
        $tokens->token = 'token';

        self::assertSame(
            PasswordBrokerContract::RESET_LINK_SENT,
            await $broker->sendResetLink(dict['email' => 'foo']),
        );
        self::assertSame(vec['recentlyCreatedToken', 'create'], $tokens->calls);
        self::assertSame(vec['token'], $user->notified);
    }

    public async function testRedirectIsReturnedByResetWhenUserCredentialsInvalid(
    ): Awaitable<void> {
        list($broker, $_, $users) = self::getBroker();
        $users->user = null;

        self::assertSame(
            PasswordBrokerContract::INVALID_USER,
            await $broker->reset(
                dict['email' => 'creds'],
                async ($_, $_) ==> {},
            ),
        );
    }

    public async function testRedirectReturnedByRemindWhenRecordDoesntExistInTable(
    ): Awaitable<void> {
        list($broker, $tokens, $users) = self::getBroker();
        $users->user = new PasswordBrokerTestUser();
        $tokens->exists = false;

        self::assertSame(
            PasswordBrokerContract::INVALID_TOKEN,
            await $broker->reset(
                dict['token' => 'token'],
                async ($_, $_) ==> {},
            ),
        );
        self::assertSame(vec[dict[]], $users->credentials);
        self::assertSame(vec['exists:token'], $tokens->calls);
    }

    public async function testResetRemovesRecordOnReminderTableAndCallsCallback(
    ): Awaitable<void> {
        list($broker, $tokens, $users) = self::getBroker();
        $user = new PasswordBrokerTestUser();
        $users->user = $user;
        $tokens->exists = true;
        $reset = new \HH\Lib\Ref<?(PasswordBrokerTestUser, string)>(null);

        self::assertSame(
            PasswordBrokerContract::PASSWORD_RESET,
            await $broker->reset(
                dict['password' => 'password', 'token' => 'token'],
                async ($user, $password) ==> {
                    $reset->value = tuple($user, $password);
                },
            ),
        );
        self::assertSame(
            vec[dict['password' => 'password']],
            $users->credentials,
        );
        self::assertSame(vec['exists:token', 'delete'], $tokens->calls);
        self::assertSame(tuple($user, 'password'), $reset->value);
    }

    public async function testExecutesCallbackInsteadOfSendingNotification(
    ): Awaitable<void> {
        list($broker, $_, $users) = self::getBroker();
        $user = new PasswordBrokerTestUser();
        $users->user = $user;
        $executed = new \HH\Lib\Ref(false);

        self::assertSame(
            PasswordBrokerContract::RESET_LINK_SENT,
            await $broker->sendResetLink(
                dict['email' => 'foo'],
                async ($_, $_) ==> {
                    $executed->value = true;
                    return null;
                },
            ),
        );
        self::assertTrue($executed->value);
        self::assertSame(vec[], $user->notified);
    }

    private static function getBroker(): (
        PasswordBroker<PasswordBrokerTestUser>,
        PasswordBrokerTestTokens,
        PasswordBrokerTestUsers,
    ) {
        $tokens = new PasswordBrokerTestTokens();
        $users = new PasswordBrokerTestUsers();
        return tuple(
            new PasswordBroker<PasswordBrokerTestUser>(
                $tokens,
                $users,
                null,
                new PasswordBrokerTestTimebox(),
            ),
            $tokens,
            $users,
        );
    }
}

final class PasswordBrokerTestTimebox extends \Illuminate\Support\Timebox {
    <<__Override>>
    protected async function usleep(int $_microseconds): Awaitable<void> {}
}

final class PasswordBrokerTestUser implements CanResetPassword {
    public vec<string> $notified = vec[];

    public function getEmailForPasswordReset(): string {
        return 'taylor@laravel.com';
    }

    public async function sendPasswordResetNotification(
        string $token,
    ): Awaitable<void> {
        $this->notified[] = $token;
    }
}

final class PasswordBrokerTestTokens implements TokenRepositoryInterface {
    public vec<string> $calls = vec[];
    public bool $recent = false;
    public bool $exists = false;
    public string $token = 'token';

    public async function create(CanResetPassword $_user): Awaitable<string> {
        $this->calls[] = 'create';
        return $this->token;
    }

    public async function exists(
        CanResetPassword $_user,
        string $token,
    ): Awaitable<bool> {
        $this->calls[] = 'exists:'.$token;
        return $this->exists;
    }

    public async function recentlyCreatedToken(
        CanResetPassword $_user,
    ): Awaitable<bool> {
        $this->calls[] = 'recentlyCreatedToken';
        return $this->recent;
    }

    public async function delete(CanResetPassword $_user): Awaitable<void> {
        $this->calls[] = 'delete';
    }

    public async function deleteExpired(): Awaitable<void> {
        $this->calls[] = 'deleteExpired';
    }
}

final class PasswordBrokerTestUsers
    implements UserProvider<PasswordBrokerTestUser> {
    public ?PasswordBrokerTestUser $user = null;
    public vec<dict<string, string>> $credentials = vec[];

    public async function retrieveById(
        string $_identifier,
    ): Awaitable<?PasswordBrokerTestUser> {
        return $this->user;
    }

    public async function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?PasswordBrokerTestUser> {
        $this->credentials[] = $credentials;
        return $this->user;
    }

    public async function validateCredentials(
        PasswordBrokerTestUser $_user,
        dict<string, string> $_credentials,
    ): Awaitable<bool> {
        return false;
    }

    public async function rehashPasswordIfRequired(
        PasswordBrokerTestUser $_user,
        dict<string, string> $_credentials,
        bool $_force = false,
    ): Awaitable<void> {}
}

<<__EntryPoint>>
async function laravel_auth_password_broker_test(): Awaitable<void> {
    await (new AuthPasswordBrokerTest())->run();
}
