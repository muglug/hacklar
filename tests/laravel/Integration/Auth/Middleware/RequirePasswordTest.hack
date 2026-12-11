namespace Hacklar\Test\Laravel\Integration\Auth\Middleware;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\{Handler, Middleware};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\Middleware\RequirePassword;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Middleware\PrefersJsonResponses;
use type Illuminate\Routing\{Router, UrlGenerator};
use type Illuminate\Session\{ArraySessionHandler, Store};

/**
 * Port of laravel/framework
 * tests/Integration/Auth/Middleware/RequirePasswordTest.php.
 *
 * The routes live on a Router and requests are dispatched through it.
 * StartSession and withSession() become a route middleware that gives the
 * request a session store holding auth.password_confirmed_at. The time is
 * a frozen Hacklar\Clock given to the middleware, in place of time();
 * auth.password_timeout is the middleware's passwordTimeout argument.
 * RequirePassword is a typed closure: RequirePassword::class.':route'
 * becomes using('route'). The redirect is BrowserAuth's 303 with a
 * relative Location, where Laravel's is a 302 to the absolute URL.
 * PrefersJsonResponses is a route middleware in front of the others, where
 * Laravel prepends it to the HTTP kernel.
 *
 * Left out: testItCanGenerateDefinitionViaStaticMethod (Laravel's static
 * using() builds a middleware string; here using() returns the closure,
 * which the other cases exercise).
 */
final class RequirePasswordTest extends TestCase {
    const int NOW = 1700000000;

    private ?Router $router = null;

    <<__Override>>
    protected function setUp(): void {
        $this->router = new Router();
    }

    private function router(): Router {
        return $this->router as nonnull;
    }

    private function requirePassword(?int $timeout = null): RequirePassword {
        return new RequirePassword(
            $this->router(),
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
            $timeout,
            new \Hacklar\Clock('UTC', self::NOW),
        );
    }

    private static function withSession(int $confirmedAt): Middleware {
        return async (Request $request, Handler $next) ==> {
            $store = new Store('laravel_session', new ArraySessionHandler(120));
            $store->put('auth.password_confirmed_at', $confirmedAt);
            $request->setSession($store);
            return await $next($request);
        };
    }

    private function defineTestRoute(
        int $confirmedAt,
        Middleware $requirePassword,
        bool $prefersJson = false,
    ): void {
        $middleware = vec[self::withSession($confirmedAt), $requirePassword];
        if ($prefersJson) {
            $prefers = new PrefersJsonResponses();
            $middleware = Vec\concat(
                vec[
                    (Request $request, Handler $next) ==>
                        $prefers->handle($request, $next),
                ],
                $middleware,
            );
        }
        $this->router()
            ->get('test-route', async $_ ==> new Response('foobar'))
            ->middleware($middleware);
    }

    private async function get(
        string $uri,
        dict<string, string> $headers = dict[],
    ): Awaitable<Response> {
        $server = dict[];
        foreach ($headers as $name => $value)
            $server['HTTP_'.Str\uppercase($name)] = $value;
        return await $this->router()
            ->dispatch(
                Request::create($uri, 'GET', dict[], dict[], dict[], $server),
            );
    }

    private static function assertRedirect(
        string $uri,
        Response $response,
    ): void {
        self::assertSame(303, $response->getStatusCode());
        self::assertSame($uri, $response->headers['Location'] ?? null);
    }

    public async function testUserSeesTheWantedPageIfThePasswordWasRecentlyConfirmed(
    ): Awaitable<void> {
        $this->defineTestRoute(self::NOW, $this->requirePassword()->using());

        $response = await $this->get('test-route');

        self::assertSame(200, $response->getStatusCode());
        self::assertSame('foobar', $response->getContent());
    }

    public async function testUserIsRedirectedToThePasswordConfirmRouteIfThePasswordWasNotRecentlyConfirmed(
    ): Awaitable<void> {
        $this->router()
            ->get('password-confirm', async $_ ==> new Response('foo'))
            ->name('password.confirm');
        $this->defineTestRoute(
            self::NOW - 10801,
            $this->requirePassword()->using(),
        );

        self::assertRedirect(
            '/password-confirm',
            await $this->get('test-route'),
        );
    }

    public async function testUserIsRedirectedToACustomRouteIfThePasswordWasNotRecentlyConfirmedAndTheCustomRouteIsSpecified(
    ): Awaitable<void> {
        $this->router()
            ->get('confirm', async $_ ==> new Response('foo'))
            ->name('my-password.confirm');
        $this->defineTestRoute(
            self::NOW - 10801,
            $this->requirePassword()->using('my-password.confirm'),
        );

        self::assertRedirect('/confirm', await $this->get('test-route'));
    }

    public async function testPrefersJsonReturnsJsonResponseForWildcardAcceptInsteadOfRedirecting(
    ): Awaitable<void> {
        $this->defineTestRoute(
            self::NOW - 10801,
            $this->requirePassword()->using(),
            true,
        );

        $response = await $this->get('test-route', dict['Accept' => '*/*']);

        self::assertSame(423, $response->getStatusCode());
        self::assertSame(
            dict['message' => 'Password confirmation required.'],
            \json_decode($response->getContent(), true),
        );
    }

    public async function testPrefersJsonStillRedirectsWhenAcceptIsExplicitHtml(
    ): Awaitable<void> {
        $this->router()
            ->get('password-confirm', async $_ ==> new Response('foo'))
            ->name('password.confirm');
        $this->defineTestRoute(
            self::NOW - 10801,
            $this->requirePassword()->using(),
            true,
        );

        self::assertRedirect(
            '/password-confirm',
            await $this->get('test-route', dict['Accept' => 'text/html']),
        );
    }

    public async function testAuthPasswordTimeoutIsConfigurable(
    ): Awaitable<void> {
        $this->router()
            ->get('password-confirm', async $_ ==> new Response('foo'))
            ->name('password.confirm');
        $this->defineTestRoute(
            self::NOW - 495,
            $this->requirePassword(500)->using(),
        );

        $response = await $this->get('test-route');
        self::assertSame(200, $response->getStatusCode());
        self::assertSame('foobar', $response->getContent());

        $this->router = new Router();
        $this->router()
            ->get('password-confirm', async $_ ==> new Response('foo'))
            ->name('password.confirm');
        $this->defineTestRoute(
            self::NOW - 501,
            $this->requirePassword(500)->using(),
        );

        self::assertRedirect(
            '/password-confirm',
            await $this->get('test-route'),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_auth_middleware_require_password_test(
): Awaitable<void> {
    await (new RequirePasswordTest())->run();
}
