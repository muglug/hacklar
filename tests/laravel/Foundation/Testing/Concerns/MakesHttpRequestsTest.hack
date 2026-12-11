namespace Hacklar\Test\Laravel\Foundation\Testing\Concerns;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Foundation\Http\Middleware\HandlePrecognitiveRequests;
use type Illuminate\Http\{RedirectResponse, Request, Response};
use type Illuminate\Routing\UrlGenerator;

/**
 * Port of laravel/framework
 * tests/Foundation/Testing/Concerns/MakesHttpRequestsTest.php.
 *
 * Routes are registered on the application's router with handlers that
 * return responses. The 'middleware.disable' binding is the
 * HackCompat\Foundation\MiddlewareDisabled marker. The session data that
 * from() sets is kept until the next request, so the tests read it from
 * the pending session data. Route URIs are registered with their leading
 * slash, as this router names routes by the path as given.
 *
 * The cases after testJsonRequestsSendTheBody are additions that cover
 * the session, exception handling and time helpers through requests.
 *
 * testWithoutAndWithMiddlewareWithParameter disables middleware entries
 * rather than container-built classes: a closure, an alias and a
 * terminable middleware, which matches by class. It checks the request
 * through a route rather than resolving the middleware class.
 *
 * Left out:
 * - testAuthenticationCredentialsAreSensitiveParameters: HHVM has no
 *   SensitiveParameter attribute.
 * - testQuerySendsRequestBodyUsingQueryMethod,
 *   testQueryJsonSendsJsonRequestBodyUsingQueryMethod: the router has no
 *   QUERY method.
 */
final class MakesHttpRequestsTest extends ApplicationTestCase {
    public function testFromSetsHeaderAndSession(): void {
        $this->from('previous/url');
        self::assertSame('previous/url', (
            $this->defaultHeaders['referer'] ?? null
        ));
        self::assertSame(
            'previous/url',
            ($this->pendingSessionData['_previous.url'] ?? null),
        );
    }

    public function testFromRouteSetsHeaderAndSession(): void {
        $this->app
            ->router()
            ->get('/previous/url', async $_ ==> new Response('ok'))
            ->name('previous-url');
        $this->fromRoute('previous-url');
        self::assertSame(
            'http://localhost/previous/url',
            ($this->defaultHeaders['referer'] ?? null),
        );
        self::assertSame(
            'http://localhost/previous/url',
            ($this->pendingSessionData['_previous.url'] ?? null),
        );
    }

    public function testFromRemoveHeader(): void {
        $this->withHeader('name', 'Milwad')->from('previous/url');
        self::assertSame('Milwad', ($this->defaultHeaders['name'] ?? null));
        $this->withoutHeader('name')->from('previous/url');
        self::assertArrayNotHasKey('name', $this->defaultHeaders);
    }

    public function testFromRemoveHeaders(): void {
        $this->withHeaders(dict['name' => 'Milwad', 'foo' => 'bar'])
            ->from('previous/url');
        self::assertSame('Milwad', ($this->defaultHeaders['name'] ?? null));
        self::assertSame('bar', ($this->defaultHeaders['foo'] ?? null));
        $this->withoutHeaders(vec['name', 'foo'])->from('previous/url');
        self::assertArrayNotHasKey('name', $this->defaultHeaders);
        self::assertArrayNotHasKey('foo', $this->defaultHeaders);
    }

    public function testWithTokenSetsAuthorizationHeader(): void {
        $this->withToken('foobar');
        self::assertSame(
            'Bearer foobar',
            ($this->defaultHeaders['Authorization'] ?? null),
        );
        $this->withToken('foobar', 'Basic');
        self::assertSame(
            'Basic foobar',
            ($this->defaultHeaders['Authorization'] ?? null),
        );
    }

    public function testWithBasicAuthSetsAuthorizationHeader(): void {
        $callback = ($username, $password) ==>
            \base64_encode($username.':'.$password);
        $username = 'foo';
        $password = 'bar';
        $this->withBasicAuth($username, $password);
        self::assertSame(
            'Basic '.$callback($username, $password),
            ($this->defaultHeaders['Authorization'] ?? null),
        );
        $password = 'buzz';
        $this->withBasicAuth($username, $password);
        self::assertSame(
            'Basic '.$callback($username, $password),
            ($this->defaultHeaders['Authorization'] ?? null),
        );
    }

    public function testWithoutTokenRemovesAuthorizationHeader(): void {
        $this->withToken('foobar');
        self::assertSame(
            'Bearer foobar',
            ($this->defaultHeaders['Authorization'] ?? null),
        );
        $this->withoutToken();
        self::assertArrayNotHasKey('Authorization', $this->defaultHeaders);
    }

    public function testWithoutAndWithMiddleware(): void {
        self::assertFalse(
            $this->app->has<\HackCompat\Foundation\MiddlewareDisabled>(),
        );
        $this->withoutMiddleware();
        self::assertTrue(
            $this->app->has<\HackCompat\Foundation\MiddlewareDisabled>(),
        );
        $this->withMiddleware();
        self::assertFalse(
            $this->app->has<\HackCompat\Foundation\MiddlewareDisabled>(),
        );
    }

    public async function testWithoutMiddlewareSkipsRouteMiddleware(
    ): Awaitable<void> {
        $this->app
            ->router()
            ->get('guarded', async $_ ==> new Response('ok'))
            ->middleware(
                async ($_request, $_next) ==> new Response('blocked', 403),
            );
        (await $this->get('guarded'))->assertForbidden();
        $this->withoutMiddleware();
        (await $this->get('guarded'))->assertOk()->assertSee('ok');
    }

    public async function testWithoutAndWithMiddlewareWithParameter(
    ): Awaitable<void> {
        $blocking = async (Request $_request, \HackCompat\Handler $_next) ==>
            new Response('blocked', 403);
        $tagging = async (Request $request, \HackCompat\Handler $next) ==> {
            $response = await $next($request);
            return $response->header('X-Tagged', 'yes');
        };
        $router = $this->app->router();
        $router->aliasMiddleware('tag', $tagging);
        $router->get('guarded', async $_ ==> new Response('ok'))
            ->middleware(vec[
                $blocking,
                \Hacklar\MiddlewareReference::alias('tag'),
                new MakesHttpRequestsTestMiddleware(),
            ]);

        (await $this->get('guarded'))->assertForbidden();

        $this->withoutMiddleware($blocking);
        self::assertTrue(
            $this->app->has<\HackCompat\Foundation\DisabledMiddleware>(),
        );
        (await $this->get('guarded'))
            ->assertOk()
            ->assertSee('okWithMiddleware')
            ->assertHeader('X-Tagged', 'yes');

        $this->withoutMiddleware(vec[
            \Hacklar\MiddlewareReference::alias('tag'),
            new MakesHttpRequestsTestMiddleware(),
        ]);
        (await $this->get('guarded'))
            ->assertOk()
            ->assertSee('ok')
            ->assertDontSee('WithMiddleware')
            ->assertHeaderMissing('X-Tagged');

        $this->withMiddleware($blocking);
        (await $this->get('guarded'))->assertForbidden();
    }

    public function testWithCookieSetCookie(): void {
        $this->withCookie('foo', 'bar');
        self::assertCount(1, $this->defaultCookies);
        self::assertSame('bar', ($this->defaultCookies['foo'] ?? null));
    }

    public function testWithCookiesSetsCookiesAndOverwritesPreviousValues(
    ): void {
        $this->withCookie('foo', 'bar');
        $this->withCookies(dict['foo' => 'baz', 'new-cookie' => 'new-value']);
        self::assertCount(2, $this->defaultCookies);
        self::assertSame('baz', ($this->defaultCookies['foo'] ?? null));
        self::assertSame('new-value', (
            $this->defaultCookies['new-cookie'] ?? null
        ));
    }

    public function testWithUnencryptedCookieSetCookie(): void {
        $this->withUnencryptedCookie('foo', 'bar');
        self::assertCount(1, $this->unencryptedCookies);
        self::assertSame('bar', ($this->unencryptedCookies['foo'] ?? null));
    }

    public function testWithUnencryptedCookiesSetsCookiesAndOverwritesPreviousValues(
    ): void {
        $this->withUnencryptedCookie('foo', 'bar');
        $this->withUnencryptedCookies(
            dict['foo' => 'baz', 'new-cookie' => 'new-value'],
        );
        self::assertCount(2, $this->unencryptedCookies);
        self::assertSame('baz', ($this->unencryptedCookies['foo'] ?? null));
        self::assertSame('new-value', (
            $this->unencryptedCookies['new-cookie'] ?? null
        ));
    }

    public function testWithoutAndWithCredentials(): void {
        $this->encryptCookies = false;
        self::assertSame(dict[], $this->prepareCookiesForJsonRequest());
        $this->withCredentials();
        $this->defaultCookies = dict['foo' => 'bar'];
        self::assertSame(
            dict['foo' => 'bar'],
            $this->prepareCookiesForJsonRequest(),
        );
    }

    public async function testFollowingRedirects(): Awaitable<void> {
        $url = $this->app->get<UrlGenerator>();
        $this->app
            ->router()
            ->get('from', async $_ ==> new RedirectResponse($url->to('to')));
        $this->app->router()->get('to', async $_ ==> new Response('OK'));
        (await $this->followingRedirects()->get('from'))
            ->assertOk()
            ->assertSee('OK');
    }

    public async function testFollowingRedirectsTerminatesInExpectedOrder(
    ): Awaitable<void> {
        $url = $this->app->get<UrlGenerator>();
        $callOrder = new \HH\Lib\Ref(vec[]);
        $middleware = new TerminatingMiddleware(
            ($request, $_) ==> {
                $callOrder->value[] = $request->path();
            },
        );
        $this->app
            ->router()
            ->get('from', async $_ ==> new RedirectResponse($url->to('to')))
            ->middleware($middleware);
        $this->app
            ->router()
            ->get('to', async $_ ==> new Response('OK'))
            ->middleware($middleware);
        await $this->followingRedirects()->get('from');
        self::assertEquals(vec['from', 'to'], $callOrder->value);
    }

    public async function testWithPrecognition(): Awaitable<void> {
        $this->withPrecognition();
        self::assertSame('true', (
            $this->defaultHeaders['Precognition'] ?? null
        ));
        $precognition = new HandlePrecognitiveRequests();
        $this->app
            ->router()
            ->get('test-route', async $_ ==> new Response('ok'))
            ->middleware(
                ($request, $next) ==> $precognition->handle($request, $next),
            );
        (await $this->get('test-route'))
            ->assertStatus(204)
            ->assertHeader('Precognition', 'true')
            ->assertHeader('Precognition-Success', 'true');
    }

    public async function testJsonRequestsSendTheBody(): Awaitable<void> {
        $this->app->router()->post(
            'echo',
            async ($request) ==> new \Illuminate\Http\JsonResponse(dict[
                'json' => $request->isJson(),
                'name' => $request->input('name'),
            ]),
        );
        (await $this->postJson('echo', dict['name' => 'Taylor']))
            ->assertOk()
            ->assertExactJson(dict['json' => true, 'name' => 'Taylor']);
        self::assertTrue(C\contains_key(
            $this->latestRequest()?->headers ?? dict[],
            'accept',
        ));
    }
    private function sessionRoutes(): void {
        $manager = new \Illuminate\Session\SessionManager($this->app, 'array');
        $this->app->instance<\Illuminate\Session\SessionManager>($manager);
        $start = new \Illuminate\Session\Middleware\StartSession($manager);
        $this->app
            ->router()
            ->get(
                'session',
                async $request ==> new Response(
                    (string)($request->session?->get('foo') as ?string),
                ),
            )
            ->middleware(($request, $next) ==> $start->handle($request, $next));
    }

    public async function testWithSessionSendsTheSessionData(
    ): Awaitable<void> {
        $this->sessionRoutes();
        $response = await $this->withSession(dict['foo' => 'bar'])
            ->get('session');
        $response->assertOk()->assertSee('bar');
        self::assertSame('bar', $this->sessionStore()?->get('foo'));
        (await $this->get('session'))->assertSee('bar');
        (await $this->flushSession()->get('session'))->assertDontSee('bar');
    }

    public async function testWithoutExceptionHandlingRethrows(
    ): Awaitable<void> {
        $this->app->router()->get('fails', async $_ ==> {
            throw new \LogicException('Broken');
        });
        $response = await $this->get('fails');
        $response->assertStatus(500);
        self::assertCount(1, $response->exceptions->all());
        $this->withoutExceptionHandling();
        await self::assertThrowsAsync(
            \LogicException::class,
            () ==> $this->get('fails'),
            'Broken',
        );
        $this->withExceptionHandling();
        (await $this->get('fails'))->assertStatus(500);
    }

    public async function testWithoutExceptionHandlingNamesMissingRoutes(
    ): Awaitable<void> {
        $this->withoutExceptionHandling();
        await self::assertThrowsAsync(
            \Hacklar\HttpError::class,
            () ==> $this->get('missing'),
            'GET http://localhost/missing',
        );
    }

    public function testTimeTravel(): void {
        $clock = $this->clock();
        $this->travelTo(new \DateTimeImmutable('2000-01-01 00:00:00'));
        $this->travel(5)->days();
        self::assertSame('2000-01-06', $clock->now()->format('Y-m-d'));
        $inside = $this->travelTo(
            new \DateTimeImmutable('2010-05-05 10:00:00'),
            $now ==> $now->format('Y-m-d'),
        );
        self::assertSame('2010-05-05', $inside);
        self::assertFalse($clock->isFrozen());
        $frozen = $this->freezeSecond() as \DateTimeImmutable;
        self::assertSame(
            $frozen->format('Y-m-d H:i:s'),
            $clock->now()->format('Y-m-d H:i:s'),
        );
        $this->travelBack();
        self::assertFalse($clock->isFrozen());
    }
}

final class TerminatingMiddleware implements \Hacklar\TerminableMiddleware {
    public function __construct(
        private (function(Request, Response): void) $callback,
    ) {}

    public function handle(
        Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<Response> {
        return $next($request);
    }

    public async function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        ($this->callback)($request, $response);
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_makes_http_requests_test(
): Awaitable<void> {
    await (new MakesHttpRequestsTest())->run();
}

final class MakesHttpRequestsTestMiddleware
    implements \Hacklar\TerminableMiddleware {
    public async function handle(
        Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<Response> {
        $response = await $next($request);
        return new Response($response->getContent().'WithMiddleware');
    }

    public async function terminate(
        Request $_request,
        Response $_response,
    ): Awaitable<void> {}
}
