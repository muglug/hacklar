namespace Hacklar\Test\Laravel\Routing;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Http\{RedirectResponse, Request, Response};
use type Illuminate\Routing\{Redirector, Route, Router, UrlGenerator};
use type Illuminate\Session\{NullSessionHandler, Store};

/**
 * Port of laravel/framework tests/Routing/RoutingRedirectorTest.php.
 *
 * Hack differences: the redirector is built for one request, with a real
 * URL generator for http://foo.com and a router in place of the Mockery
 * URL double, and the session is the request's. to(), guest(), intended()
 * and back() only accept local targets and redirect to the local path, so
 * their target URLs are paths ('/bar' rather than 'http://foo.com/bar');
 * away() is the way to leave the application. Laravel's to() secure flag
 * is secure(). Route, signed route and secure redirects are absolute, as
 * the generator makes them; the signed cases check the signature query
 * rather than a stubbed 'secret'.
 * Left out: testAction (controller actions are typed
 * UrlControllerAction references, covered by the URL generator ports).
 */
final class RoutingRedirectorTest extends TestCase {
    private Request $request;
    private Store $session;
    private Router $router;
    private Redirector $redirect;

    public function __construct() {
        list($this->request, $this->session, $this->router, $this->redirect) =
            self::make();
    }

    <<__Override>>
    protected function setUp(): void {
        list($this->request, $this->session, $this->router, $this->redirect) =
            self::make();
    }

    private static function make(): (Request, Store, Router, Redirector) {
        $request = Request::create('http://foo.com/', 'GET');
        $request->setRouteResolver(
            () ==> new Route(
                vec[\Hacklar\Method::GET],
                '/',
                async $_ ==> new Response(''),
            ),
        );
        $session = new Store('test', new NullSessionHandler());
        $request->session = $session;
        $router = new Router();
        return tuple(
            $request,
            $session,
            $router,
            new Redirector(
                $request,
                new UrlGenerator('http://foo.com', \HH\Lib\Str\repeat('k', 32)),
                $router,
            ),
        );
    }

    public function testBasicRedirectTo(): void {
        $response = $this->redirect->to('/bar');

        self::assertInstanceOf(RedirectResponse::class, $response);
        self::assertSame('/bar', $response->getTargetUrl());
        self::assertSame(302, $response->getStatusCode());
        self::assertSame($this->session, $response->getSession());
    }

    public function testComplexRedirectTo(): void {
        $response = $this->redirect->secure(
            '/bar',
            303,
            dict['X-RateLimit-Limit' => '60', 'X-RateLimit-Remaining' => '59'],
        );

        self::assertSame('https://foo.com/bar', $response->getTargetUrl());
        self::assertSame(303, $response->getStatusCode());
        self::assertSame('60', $response->headers['X-RateLimit-Limit'] ?? null);
        self::assertSame(
            '59',
            $response->headers['X-RateLimit-Remaining'] ?? null,
        );
    }

    public function testGuestPutCurrentUrlInSession(): void {
        $request = Request::create('http://foo.com/bar', 'GET');
        $request->setRouteResolver(
            () ==> new Route(
                vec[\Hacklar\Method::GET],
                '/bar',
                async $_ ==> new Response(''),
            ),
        );
        $request->session = $this->session;

        $response = (new Redirector($request))->guest('/login');

        self::assertSame('/login', $response->getTargetUrl());
        self::assertSame('/bar', $this->session->get('url.intended'));
    }

    public function testGuestPutPreviousUrlInSession(): void {
        $request = Request::create('http://foo.com/', 'POST');
        $request->session = $this->session;
        $this->session->setPreviousUrl('http://foo.com/bar');

        $response = (new Redirector($request))->guest('/login');

        self::assertSame('/login', $response->getTargetUrl());
        self::assertSame('/bar', $this->session->get('url.intended'));
    }

    public function testIntendedRedirectToIntendedUrlInSession(): void {
        $this->session->put('url.intended', 'http://foo.com/bar');

        $response = $this->redirect->intended('/');

        self::assertSame('/bar', $response->getTargetUrl());
        self::assertNull($this->session->get('url.intended'));
    }

    public function testIntendedWithoutIntendedUrlInSession(): void {
        $this->session->forget('url.intended');

        // without fallback url
        $response = $this->redirect->intended();
        self::assertSame('/', $response->getTargetUrl());

        // with a fallback url
        $response = $this->redirect->intended('/bar');
        self::assertSame('/bar', $response->getTargetUrl());
    }

    public function testRefreshRedirectToCurrentUrl(): void {
        $request = Request::create('http://foo.com/bar', 'GET');

        $response = (new Redirector($request))->refresh();

        self::assertSame('/bar', $response->getTargetUrl());
    }

    public function testBackRedirectToHttpReferer(): void {
        $request = Request::create(
            'http://foo.com/',
            'GET',
            dict[],
            dict[],
            dict[],
            dict['HTTP_REFERER' => 'http://foo.com/bar'],
        );

        $response = (new Redirector($request))->back();

        self::assertSame('/bar', $response->getTargetUrl());
    }

    public function testAwayDoesntValidateTheUrl(): void {
        $response = $this->redirect->away('bar');

        self::assertSame('bar', $response->getTargetUrl());
    }

    public function testSecureRedirectToHttpsUrl(): void {
        $response = $this->redirect->secure('/bar');

        self::assertSame('https://foo.com/bar', $response->getTargetUrl());
    }

    public function testRoute(): void {
        $this->router->get('/bar', async $_ ==> new Response(''))->name('home');

        $response = $this->redirect->route('home');

        self::assertSame('http://foo.com/bar', $response->getTargetUrl());
    }

    public function testSignedRoute(): void {
        $this->router->get('/bar', async $_ ==> new Response(''))->name('home');

        $response = $this->redirect->signedRoute('home');

        self::assertTrue(\HH\Lib\Str\starts_with(
            $response->getTargetUrl(),
            'http://foo.com/bar?signature=',
        ));
    }

    public function testTemporarySignedRoute(): void {
        $this->router->get('/bar', async $_ ==> new Response(''))->name('home');

        $response = $this->redirect->temporarySignedRoute('home', 10);

        self::assertTrue(\HH\Lib\Str\starts_with(
            $response->getTargetUrl(),
            'http://foo.com/bar?expires=',
        ));
        self::assertTrue(
            \HH\Lib\Str\contains($response->getTargetUrl(), '&signature='),
        );
    }

    public function testItSetsAndGetsValidIntendedUrl(): void {
        $result = $this->redirect->setIntendedUrl('http://foo.com/bar');

        self::assertSame($this->redirect, $result);
        self::assertSame('/bar', $this->redirect->getIntendedUrl());
    }
}

<<__EntryPoint>>
async function laravel_routing_routing_redirector_test(): Awaitable<void> {
    await (new RoutingRedirectorTest())->run();
}
