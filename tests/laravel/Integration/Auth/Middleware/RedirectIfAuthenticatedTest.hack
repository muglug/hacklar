namespace Hacklar\Test\Laravel\Integration\Auth\Middleware;

use type HackCompat\Handler;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Auth\{AuthManager, GenericUser};
use type Illuminate\Auth\Middleware\RedirectIfAuthenticated;
use type Illuminate\Http\{RedirectResponse, Request, Response};
use type Illuminate\Routing\Router;

/**
 * Port of laravel/framework
 * tests/Integration/Auth/Middleware/RedirectIfAuthenticatedTest.php.
 *
 * The routes live on a Router that the middleware is given, so its default
 * destination can look for dashboard and home routes. actingAs() becomes
 * a request guard that signs in the user when the request carries an
 * X-User header, in place of a database user and session; requests are
 * dispatched through the router. Redirects are checked through the
 * RedirectResponse's target URL.
 */
final class RedirectIfAuthenticatedTest extends TestCase {
    private ?Router $router = null;

    <<__Override>>
    protected function setUp(): void {
        $router = new Router();
        $auth = new AuthManager<GenericUser>(
            'web',
            dict['web' => shape('driver' => 'header')],
        );
        $auth->viaRequest(
            'header',
            async ($request, $_provider) ==> {
                $id = $request->header('x-user');
                return $id is null ? null : new GenericUser(dict['id' => $id]);
            },
            $user ==> (string)$user->getAuthIdentifier(),
        );
        $middleware = new RedirectIfAuthenticated<GenericUser>($auth, $router);
        $router->get('/login', async $_ ==> new Response('Login Form'))
            ->middleware(
                (Request $request, Handler $next) ==>
                    $middleware->handle($request, $next),
            );
        $this->router = $router;
    }

    private function router(): Router {
        return $this->router as nonnull;
    }

    private async function get(
        string $uri,
        bool $actingAs,
    ): Awaitable<Response> {
        return await $this->router()
            ->dispatch(Request::create(
                $uri,
                'GET',
                dict[],
                dict[],
                dict[],
                $actingAs ? dict['HTTP_X_USER' => '1'] : dict[],
            ));
    }

    private static function assertRedirect(
        string $uri,
        Response $response,
    ): void {
        self::assertInstanceOf(RedirectResponse::class, $response);
        self::assertSame(302, $response->getStatusCode());
        self::assertSame($uri, ($response as RedirectResponse)->getTargetUrl());
    }

    public async function testWhenDashboardNamedRouteIsAvailable(
    ): Awaitable<void> {
        $this->router()
            ->get(
                '/named-dashboard',
                async $_ ==> new Response('Named Dashboard'),
            )
            ->name('dashboard');

        self::assertRedirect(
            '/named-dashboard',
            await $this->get('/login', true),
        );
    }

    public async function testWhenHomeNamedRouteIsAvailable(): Awaitable<void> {
        $this->router()
            ->get('/named-home', async $_ ==> new Response('Named Home'))
            ->name('home');

        self::assertRedirect('/named-home', await $this->get('/login', true));
    }

    public async function testWhenDashboardSlugIsAvailable(): Awaitable<void> {
        $this->router()
            ->get('/dashboard', async $_ ==> new Response('My Dashboard'));

        self::assertRedirect('/dashboard', await $this->get('/login', true));
    }

    public async function testWhenHomeSlugIsAvailable(): Awaitable<void> {
        $this->router()
            ->get('/home', async $_ ==> new Response('My Home'))
            ->name('home');

        self::assertRedirect('/home', await $this->get('/login', true));
    }

    public async function testWhenHomeOrDashboardAreNotAvailable(
    ): Awaitable<void> {
        self::assertRedirect('/', await $this->get('/login', true));
    }

    public async function testWhenGuest(): Awaitable<void> {
        $response = await $this->get('/login', false);

        self::assertSame(200, $response->getStatusCode());
        self::assertStringContainsString('Login Form', $response->getContent());
    }
}

<<__EntryPoint>>
async function laravel_integration_auth_middleware_redirect_if_authenticated_test(
): Awaitable<void> {
    await (new RedirectIfAuthenticatedTest())->run();
}
