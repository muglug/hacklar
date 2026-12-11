namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\GenericUser;
use type Illuminate\Contracts\Auth\Guard;
use type Illuminate\Foundation\Testing\Concerns\InteractsWithAuthentication;
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Foundation/FoundationAuthenticationTest.php.
 *
 * The Hack assertions take the guard itself, so no AuthManager or
 * application is built. Laravel's assertCredentials() asks the guard's
 * user provider to retrieve and validate the user; the Hack assertion asks
 * the guard to validate the credentials, so the mocked provider is the
 * test guard's credential check.
 */
final class FoundationAuthenticationTest extends TestCase {
    use InteractsWithAuthentication;

    const dict<string, string> CREDENTIALS = dict[
        'email' => 'someone@laravel.com',
        'password' => 'secret_password',
    ];

    public function latestRequest(): ?Request {
        return null;
    }

    public async function testAssertAuthenticated(): Awaitable<void> {
        await $this->assertAuthenticated(
            self::getRealGuard(new GenericUser(dict['id' => 1])),
        );
    }

    public async function testAssertGuest(): Awaitable<void> {
        await $this->assertGuest(self::getRealGuard());
    }

    public async function testAssertAuthenticatedAs(): Awaitable<void> {
        $guard = self::getRealGuard(new GenericUser(dict['id' => 1]));
        $user = new GenericUser(dict['id' => 1]);

        await $this->assertAuthenticatedAs($user, $guard);
    }

    public async function testAssertCredentials(): Awaitable<void> {
        await $this->assertCredentials(self::CREDENTIALS, self::getRealGuard());
    }

    public async function testAssertCredentialsMissing(): Awaitable<void> {
        await $this->assertInvalidCredentials(
            dict['email' => 'invalid', 'password' => 'credentials'],
            self::getRealGuard(),
        );
    }

    private static function getRealGuard(
        ?GenericUser $user = null,
    ): FoundationAuthenticationTestGuard {
        return new FoundationAuthenticationTestGuard(
            $user,
            $credentials ==> $credentials === self::CREDENTIALS,
        );
    }
}

final class FoundationAuthenticationTestGuard implements Guard<GenericUser> {
    public function __construct(
        private ?GenericUser $user,
        private (function(dict<string, string>): bool) $validCredentials,
    ) {}

    public async function user(Request $_request): Awaitable<?GenericUser> {
        return $this->user;
    }

    public async function id(Request $_request): Awaitable<?string> {
        return $this->user?->getAuthIdentifier();
    }

    public async function check(Request $_request): Awaitable<bool> {
        return $this->user is nonnull;
    }

    public async function guest(Request $_request): Awaitable<bool> {
        return $this->user is null;
    }

    public function hasUser(Request $_request): bool {
        return $this->user is nonnull;
    }

    public async function validate(
        dict<string, string> $credentials = dict[],
    ): Awaitable<bool> {
        $valid = $this->validCredentials;
        return $valid($credentials);
    }

    public async function setUser(
        Request $_request,
        \Illuminate\Contracts\Auth\Authenticatable $user,
    ): Awaitable<this> {
        $this->user = $user as GenericUser;
        return $this;
    }
}

<<__EntryPoint>>
async function laravel_foundation_authentication_test(): Awaitable<void> {
    await (new FoundationAuthenticationTest())->run();
}
