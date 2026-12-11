namespace Hacklar\Test\Laravel\Auth;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\{AuthManager, GenericUser};
use type Illuminate\Contracts\Auth\{Guard, UserProvider};
use type Illuminate\Http\Request;

/**
 * Port of laravel/framework tests/Auth/AuthTokenGuardTest.php.
 *
 * Hack differences: the token guard with Laravel's input key, storage key
 * and hash flag is AuthManager's token driver (createTokenDriver), built
 * over a recording user provider instead of a Mockery double; the request
 * is passed to each call. The user's principal is its auth identifier, so
 * id() returns a string.
 * Left out: testUserCanBeRetrievedByAuthHeaders and
 * testUserCanBeRetrievedByAuthHeadersWithCustomField (the HTTP basic
 * password is not read as a token),
 * testItAllowsToPassCustomRequestInSetterAndUseItForValidation (the
 * request is a parameter, so there is no setRequest()), and the non-string
 * token cases testUserCannotBeRetrievedWithNonStringToken and
 * testValidateRejectsNonStringToken (credentials are typed strings).
 */
final class AuthTokenGuardTest extends TestCase {
    public async function testUserCanBeRetrievedByQueryStringVariable(
    ): Awaitable<void> {
        $provider = new AuthTokenGuardTestProvider(dict['api_token' => 'foo']);
        $guard = self::guard($provider);
        $request = Request::create('/', 'GET', dict['api_token' => 'foo']);

        $user = await $guard->user($request);

        self::assertSame('1', $user?->getAuthIdentifier());
        self::assertTrue(await $guard->check($request));
        self::assertFalse(await $guard->guest($request));
        self::assertSame('1', await $guard->id($request));
    }

    public async function testTokenCanBeHashed(): Awaitable<void> {
        $provider = new AuthTokenGuardTestProvider(
            dict['api_token' => \hash('sha256', 'foo') as string],
        );
        $guard = self::guard($provider, shape('hash' => true));
        $request = Request::create('/', 'GET', dict['api_token' => 'foo']);

        self::assertSame(
            '1',
            (await $guard->user($request))?->getAuthIdentifier(),
        );
        self::assertTrue(await $guard->check($request));
    }

    public async function testUserCanBeRetrievedByBearerToken(
    ): Awaitable<void> {
        $provider = new AuthTokenGuardTestProvider(dict['api_token' => 'foo']);
        $guard = self::guard($provider);
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_AUTHORIZATION' => 'Bearer foo'],
        );

        self::assertSame(
            '1',
            (await $guard->user($request))?->getAuthIdentifier(),
        );
    }

    public async function testValidateCanDetermineIfCredentialsAreValid(
    ): Awaitable<void> {
        $guard = self::guard(
            new AuthTokenGuardTestProvider(dict['api_token' => 'foo']),
        );

        self::assertTrue(await $guard->validate(dict['api_token' => 'foo']));
    }

    public async function testValidateHashesTokenWhenHashingIsEnabled(
    ): Awaitable<void> {
        $guard = self::guard(
            new AuthTokenGuardTestProvider(
                dict['api_token' => \hash('sha256', 'foo') as string],
            ),
            shape('hash' => true),
        );

        self::assertTrue(await $guard->validate(dict['api_token' => 'foo']));
    }

    public async function testValidateCanDetermineIfCredentialsAreInvalid(
    ): Awaitable<void> {
        $guard = self::guard(
            new AuthTokenGuardTestProvider(dict['api_token' => 'bar']),
        );

        self::assertFalse(await $guard->validate(dict['api_token' => 'foo']));
    }

    public async function testValidateIfApiTokenIsEmpty(): Awaitable<void> {
        $provider = new AuthTokenGuardTestProvider(dict['api_token' => '']);
        $guard = self::guard($provider);

        self::assertFalse(await $guard->validate(dict['api_token' => '']));
        self::assertSame(0, $provider->calls);
    }

    public async function testUserCanBeRetrievedByBearerTokenWithCustomKey(
    ): Awaitable<void> {
        $provider =
            new AuthTokenGuardTestProvider(dict['custom_token_field' => 'foo']);
        $guard = self::guard($provider, shape(
            'input_key' => 'custom_token_field',
            'storage_key' => 'custom_token_field',
        ));
        $request = Request::create(
            '/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_AUTHORIZATION' => 'Bearer foo'],
        );

        self::assertSame(
            '1',
            (await $guard->user($request))?->getAuthIdentifier(),
        );
    }

    public async function testUserCanBeRetrievedByQueryStringVariableWithCustomKey(
    ): Awaitable<void> {
        $provider =
            new AuthTokenGuardTestProvider(dict['custom_token_field' => 'foo']);
        $guard = self::guard($provider, shape(
            'input_key' => 'custom',
            'storage_key' => 'custom_token_field',
        ));
        $request = Request::create('/', 'GET', dict['custom' => 'foo']);

        self::assertSame(
            '1',
            (await $guard->user($request))?->getAuthIdentifier(),
        );
        self::assertTrue(await $guard->check($request));
        self::assertSame('1', await $guard->id($request));
    }

    public async function testValidateCanDetermineIfCredentialsAreValidWithCustomKey(
    ): Awaitable<void> {
        $guard = self::guard(
            new AuthTokenGuardTestProvider(dict['custom_token_field' => 'foo']),
            shape(
                'input_key' => 'custom',
                'storage_key' => 'custom_token_field',
            ),
        );

        self::assertTrue(await $guard->validate(dict['custom' => 'foo']));
    }

    public async function testValidateCanDetermineIfCredentialsAreInvalidWithCustomKey(
    ): Awaitable<void> {
        $guard = self::guard(
            new AuthTokenGuardTestProvider(dict['custom_token_field' => 'bar']),
            shape(
                'input_key' => 'custom',
                'storage_key' => 'custom_token_field',
            ),
        );

        self::assertFalse(await $guard->validate(dict['custom' => 'foo']));
    }

    public async function testValidateIfApiTokenIsEmptyWithCustomKey(
    ): Awaitable<void> {
        $guard = self::guard(
            new AuthTokenGuardTestProvider(dict['custom_token_field' => '']),
            shape(
                'input_key' => 'custom',
                'storage_key' => 'custom_token_field',
            ),
        );

        self::assertFalse(await $guard->validate(dict['custom' => '']));
    }

    private static function guard(
        AuthTokenGuardTestProvider $provider,
        shape(
            ?'input_key' => string,
            ?'storage_key' => string,
            ?'hash' => bool,
        ) $options = shape(),
    ): Guard<GenericUser> {
        $config = shape('driver' => 'token', 'provider' => 'users');
        $inputKey = $options['input_key'] ?? null;
        if ($inputKey is nonnull) $config['input_key'] = $inputKey;
        $storageKey = $options['storage_key'] ?? null;
        if ($storageKey is nonnull) $config['storage_key'] = $storageKey;
        $hash = $options['hash'] ?? null;
        if ($hash is nonnull) $config['hash'] = $hash;
        return (
            new AuthManager<GenericUser>(
                'api',
                dict['api' => $config],
                dict['users' => 'test'],
            )
        )
            ->provider('test', $_ ==> $provider)
            ->guard('api');
    }
}

// Returns user 1 for the expected credentials, counting lookups.
final class AuthTokenGuardTestProvider implements UserProvider<GenericUser> {
    public int $calls = 0;

    public function __construct(private dict<string, string> $expected) {}

    public async function retrieveById(string $_id): Awaitable<?GenericUser> {
        return null;
    }

    public async function retrieveByCredentials(
        dict<string, string> $credentials,
    ): Awaitable<?GenericUser> {
        $this->calls++;
        return $credentials === $this->expected
            ? new GenericUser(dict['id' => 1])
            : null;
    }

    public async function validateCredentials(
        GenericUser $_user,
        dict<string, string> $_credentials,
    ): Awaitable<bool> {
        return false;
    }

    public async function rehashPasswordIfRequired(
        GenericUser $_user,
        dict<string, string> $_credentials,
        bool $_force = false,
    ): Awaitable<void> {}
}

<<__EntryPoint>>
async function laravel_auth_token_guard_test(): Awaitable<void> {
    await (new AuthTokenGuardTest())->run();
}
