namespace Illuminate\Foundation\Testing\Concerns;

use type Illuminate\Contracts\Auth\{Authenticatable, Guard};
use type Illuminate\Http\Request;

/**
 * Laravel's authentication helpers for tests. Hack differences:
 * - Guards are typed by their user class and keep the user on the request,
 *   so the guard itself is passed rather than its name, and actingAs()
 *   sets the user on each request the test sends.
 * - The assertions are async and check the last request the test sent, or
 *   a fresh request when none was sent.
 * - assertCredentials() asks the guard to validate the credentials.
 */
trait InteractsWithAuthentication {
    require extends \HackCompat\Testing\TestCase;

    protected ?(function(Request): Awaitable<void>) $actingAsCallback = null;

    // Provided by MakesHttpRequests.
    abstract public function latestRequest(): ?Request;

    // Set the currently logged in user for the application.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function actingAs<TUser as nonnull>(
        TUser $user,
        Guard<TUser> $guard,
    ): this {
        return $this->be($user, $guard);
    }

    // Send the following requests without an authenticated user.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function actingAsGuest(): this {
        $this->actingAsCallback = null;
        return $this;
    }

    // Set the currently logged in user for the application.
    public function be<TUser as nonnull>(
        TUser $user,
        Guard<TUser> $guard,
    ): this {
        $this->actingAsCallback = async (Request $request) ==> {
            await $guard->setUser($request, $user);
        };
        return $this;
    }

    // Assert that the user is authenticated.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function assertAuthenticated<TUser as nonnull>(
        Guard<TUser> $guard,
    ): Awaitable<this> {
        static::assertTrue(
            await $this->isAuthenticated($guard),
            'The user is not authenticated',
        );
        return $this;
    }

    // Assert that the user is not authenticated.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function assertGuest<TUser as nonnull>(
        Guard<TUser> $guard,
    ): Awaitable<this> {
        static::assertFalse(
            await $this->isAuthenticated($guard),
            'The user is authenticated',
        );
        return $this;
    }

    // Return true if the user is authenticated, false otherwise.
    protected function isAuthenticated<TUser as nonnull>(
        Guard<TUser> $guard,
    ): Awaitable<bool> {
        return $guard->check($this->authenticationRequest());
    }

    // Assert that the user is authenticated as the given user.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function assertAuthenticatedAs<TUser as Authenticatable>(
        TUser $user,
        Guard<TUser> $guard,
    ): Awaitable<this> {
        $expected = await $guard->user($this->authenticationRequest());
        static::assertNotNull(
            $expected,
            'The current user is not authenticated.',
        );
        $expected as nonnull;
        static::assertInstanceOf(
            \get_class($expected),
            $user,
            'The currently authenticated user is not who was expected',
        );
        static::assertSame(
            $expected->getAuthIdentifier(),
            $user->getAuthIdentifier(),
            'The currently authenticated user is not who was expected',
        );
        return $this;
    }

    // Assert that the given credentials are valid.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function assertCredentials<TUser as nonnull>(
        dict<string, string> $credentials,
        Guard<TUser> $guard,
    ): Awaitable<this> {
        static::assertTrue(
            await $this->hasCredentials($credentials, $guard),
            'The given credentials are invalid.',
        );
        return $this;
    }

    // Assert that the given credentials are invalid.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function assertInvalidCredentials<TUser as nonnull>(
        dict<string, string> $credentials,
        Guard<TUser> $guard,
    ): Awaitable<this> {
        static::assertFalse(
            await $this->hasCredentials($credentials, $guard),
            'The given credentials are valid.',
        );
        return $this;
    }

    // Return true if the credentials are valid, false otherwise.
    protected function hasCredentials<TUser as nonnull>(
        dict<string, string> $credentials,
        Guard<TUser> $guard,
    ): Awaitable<bool> {
        return $guard->validate($credentials);
    }

    // Set the acting user on a request the test is about to send.
    protected async function applyAuthenticationToRequest(
        Request $request,
    ): Awaitable<void> {
        $callback = $this->actingAsCallback;
        if ($callback is nonnull) await $callback($request);
    }

    private function authenticationRequest(): Request {
        return $this->latestRequest() ?? Request::create('/');
    }
}
