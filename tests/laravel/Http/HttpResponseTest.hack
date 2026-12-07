namespace Hacklar\Test\Laravel\Http;

use type HackCompat\Http\Cookie;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Support\{Arrayable, Jsonable};
use type Illuminate\Http\{RedirectResponse, Request, Response};
use type Illuminate\Session\{NullSessionHandler, Store};
use type Illuminate\Support\{MessageBag, ViewErrorBag};

/**
 * Port of laravel/framework tests/Http/HttpResponseTest.php.
 *
 * Headers are the response's public dict, so $response->headers->get()
 * reads the dict, and cookies are read from the Set-Cookie lines the
 * response sends (HttpRedirectResponseTest::cookies). withoutCookie and
 * withoutCookies take cookie names, as the port's do. Mockery's
 * MessageProvider double is a MessageBag.
 *
 * Left out:
 * - The deprecation handler in testConstructorInitializesHeadersWithoutDeprecation:
 *   headers are a plain dict, so there is no deprecated property to set;
 *   the status, header and content assertions are kept.
 * - testRenderablesAreRendered: there is no Renderable contract (views are
 *   XHP).
 * - testResponseCookiesInheritRequestSecureState: Symfony's prepare() and
 *   Cookie objects held by the response are not ported; cookies are sent as
 *   Set-Cookie lines.
 * - The ResponseHeaderBag and HeaderBag cases of testWithHeaders: there
 *   are no header bags; withHeaders takes a dict.
 * - testMagicCall and testMagicCallException: Hack has no __call.
 */
final class HttpResponseTest extends TestCase {
    public function testConstructorInitializesHeadersWithoutDeprecation(
    ): void {
        $response =
            new Response(dict['foo' => 'bar'], 201, dict['X-Test' => 'value']);

        self::assertSame(201, $response->getStatusCode());
        self::assertSame('value', $response->headers['X-Test'] ?? null);
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );
        self::assertSame('{"foo":"bar"}', $response->getContent());
    }

    public function testJsonResponsesAreConvertedAndHeadersAreSet(): void {
        $response = new Response(new ArrayableStub());
        self::assertSame('{"foo":"bar"}', $response->getContent());
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );

        $response = new Response(new JsonableStub());
        self::assertSame('foo', $response->getContent());
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );

        $response = new Response(new ArrayableAndJsonableStub());
        self::assertSame('{"foo":"bar"}', $response->getContent());
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );

        $response = new Response();
        $response->setContent(dict['foo' => 'bar']);
        self::assertSame('{"foo":"bar"}', $response->getContent());
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );

        $response = new Response(new JsonSerializableStub());
        self::assertSame('{"foo":"bar"}', $response->getContent());
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );

        $response = new Response(new ArrayableStub());
        self::assertSame('{"foo":"bar"}', $response->getContent());
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );

        $response->setContent('{"foo": "bar"}');
        self::assertSame('{"foo": "bar"}', $response->getContent());
        self::assertSame(
            'application/json',
            $response->headers['Content-Type'] ?? null,
        );
    }

    public function testHeader(): void {
        $response = new Response();
        self::assertNull($response->headers['foo'] ?? null);
        $response->header('foo', 'bar');
        self::assertSame('bar', $response->headers['foo'] ?? null);
        $response->header('foo', 'baz', false);
        self::assertSame('bar', $response->headers['foo'] ?? null);
        $response->header('foo', 'baz');
        self::assertSame('baz', $response->headers['foo'] ?? null);
    }

    public function testWithCookie(): void {
        $response = new Response();
        self::assertCount(0, HttpRedirectResponseTest::cookies($response));
        self::assertEquals(
            $response,
            $response->withCookie(new Cookie('foo', 'bar')),
        );
        $cookies = HttpRedirectResponseTest::cookies($response);
        self::assertCount(1, $cookies);
        self::assertSame('foo=bar', $cookies[0]);
    }

    public function testWithCookies(): void {
        $response = new Response();
        self::assertCount(0, HttpRedirectResponseTest::cookies($response));
        self::assertEquals(
            $response,
            $response->withCookies(vec[
                new Cookie('foo', 'bar'),
                new Cookie('baz', 'qux'),
            ]),
        );
        $cookies = HttpRedirectResponseTest::cookies($response);
        self::assertCount(2, $cookies);
        self::assertSame('foo=bar', $cookies[0]);
        self::assertSame('baz=qux', $cookies[1]);
    }

    public function testWithoutCookie(): void {
        $response = new Response();
        self::assertCount(0, HttpRedirectResponseTest::cookies($response));
        self::assertEquals($response, $response->withoutCookie('foo'));
        $cookies = HttpRedirectResponseTest::cookies($response);
        self::assertCount(1, $cookies);
        self::assertTrue(\HH\Lib\Str\starts_with($cookies[0], 'foo='));
    }

    public function testWithoutCookies(): void {
        $response = new Response();
        self::assertCount(0, HttpRedirectResponseTest::cookies($response));
        self::assertEquals(
            $response,
            $response->withoutCookies(vec['foo', 'baz']),
        );
        $cookies = HttpRedirectResponseTest::cookies($response);
        self::assertCount(2, $cookies);
        self::assertTrue(\HH\Lib\Str\starts_with($cookies[0], 'foo='));
        self::assertTrue(\HH\Lib\Str\starts_with($cookies[1], 'baz='));
    }

    public function testGetOriginalContent(): void {
        $arr = dict['foo' => 'bar'];
        $response = new Response();
        $response->setContent($arr);
        self::assertSame($arr, $response->getOriginalContent());
    }

    public function testGetOriginalContentRetrievesTheFirstOriginalContent(
    ): void {
        $previousResponse = new Response(dict['foo' => 'bar']);
        $response = new Response($previousResponse);

        self::assertSame(dict['foo' => 'bar'], $response->getOriginalContent());
    }

    public function testSetAndRetrieveStatusCode(): void {
        $response = new Response('foo');
        $response->setStatusCode(404);
        self::assertSame(404, $response->getStatusCode());
    }

    public function testSetStatusCodeAndRetrieveStatusText(): void {
        $response = new Response('foo');
        $response->setStatusCode(404);
        self::assertSame('Not Found', $response->statusText());
    }

    public function testOnlyInputOnRedirect(): void {
        $response = new RedirectResponse('foo.bar');
        $response->setRequest(
            Request::create('/', 'GET', dict['name' => 'Taylor', 'age' => 26]),
        );
        $session = new Store('test', new NullSessionHandler());
        $response->setSession($session);
        $response->onlyInput('name');

        self::assertSame(dict['name' => 'Taylor'], $session->getOldInput());
        self::assertContains('_old_input', self::flashed($session));
    }

    public function testExceptInputOnRedirect(): void {
        $response = new RedirectResponse('foo.bar');
        $response->setRequest(
            Request::create('/', 'GET', dict['name' => 'Taylor', 'age' => 26]),
        );
        $session = new Store('test', new NullSessionHandler());
        $response->setSession($session);
        $response->exceptInput('age');

        self::assertSame(dict['name' => 'Taylor'], $session->getOldInput());
        self::assertContains('_old_input', self::flashed($session));
    }

    public function testFlashingErrorsOnRedirect(): void {
        $response = new RedirectResponse('foo.bar');
        $response->setRequest(
            Request::create('/', 'GET', dict['name' => 'Taylor', 'age' => 26]),
        );
        $session = new Store('test', new NullSessionHandler());
        $response->setSession($session);
        $provider = new MessageBag(dict['name' => vec['required']]);
        $response->withErrors($provider);

        self::assertContains('errors', self::flashed($session));
        $errors = $session->get('errors');
        self::assertInstanceOf(ViewErrorBag::class, $errors);
        self::assertSame(
            vec['required'],
            ($errors as ViewErrorBag)->getBag('default')->get('name'),
        );
    }

    public function testSettersGettersOnRequest(): void {
        $response = new RedirectResponse('foo.bar');
        self::assertNull($response->getRequest());
        self::assertNull($response->getSession());

        $request = Request::create('/', 'GET');
        $session = new Store('test', new NullSessionHandler());
        $response->setRequest($request);
        $response->setSession($session);
        self::assertSame($request, $response->getRequest());
        self::assertSame($session, $response->getSession());
    }

    public function testRedirectWithErrorsArrayConvertsToMessageBag(): void {
        $response = new RedirectResponse('foo.bar');
        $response->setRequest(
            Request::create('/', 'GET', dict['name' => 'Taylor', 'age' => 26]),
        );
        $session = new Store('test', new NullSessionHandler());
        $response->setSession($session);
        $provider = dict['foo' => 'bar'];
        $response->withErrors($provider);

        self::assertContains('errors', self::flashed($session));
        $errors = $session->get('errors');
        self::assertInstanceOf(ViewErrorBag::class, $errors);
        self::assertSame(
            vec['bar'],
            ($errors as ViewErrorBag)->getBag('default')->get('foo'),
        );
    }

    public function testWithHeaders(): void {
        $response = new Response(null, 200, dict['foo' => 'bar']);
        self::assertSame('bar', $response->headers['foo'] ?? null);

        $response->withHeaders(dict['foo' => 'BAR', 'bar' => 'baz']);
        self::assertSame('BAR', $response->headers['foo'] ?? null);
        self::assertSame('baz', $response->headers['bar'] ?? null);
    }

    public function testWithoutHeader(): void {
        $response = new Response(
            null,
            200,
            dict['foo' => 'bar', 'baz' => 'qux', 'zal' => 'ter'],
        );
        self::assertSame('bar', $response->headers['foo'] ?? null);
        self::assertSame('qux', $response->headers['baz'] ?? null);
        self::assertSame('ter', $response->headers['zal'] ?? null);

        // Test removing single header
        $result = $response->withoutHeader('foo');
        self::assertSame($response, $result);
        self::assertNull($response->headers['foo'] ?? null);
        self::assertSame('qux', $response->headers['baz'] ?? null);
        self::assertSame('ter', $response->headers['zal'] ?? null);

        // Test removing multiple headers at once
        $response->withoutHeader(vec['baz', 'zal']);
        self::assertNull($response->headers['baz'] ?? null);
        self::assertNull($response->headers['zal'] ?? null);
    }

    private static function flashed(Store $session): vec<mixed> {
        $keys = $session->get('_flash.new', vec[]);
        return $keys is vec<_> ? $keys : vec[];
    }
}

final class ArrayableStub implements Arrayable<string, string> {
    public function toArray(): dict<string, string> {
        return dict['foo' => 'bar'];
    }
}

final class ArrayableAndJsonableStub
    implements Arrayable<string, string>, Jsonable {
    public function toJson(int $_options = 0): string {
        return '{"foo":"bar"}';
    }

    public function toArray(): dict<string, string> {
        return dict[];
    }
}

final class JsonableStub implements Jsonable {
    public function toJson(int $_options = 0): string {
        return 'foo';
    }
}

final class JsonSerializableStub implements \JsonSerializable {
    public function jsonSerialize(): dict<string, string> {
        return dict['foo' => 'bar'];
    }
}

<<__EntryPoint>>
async function laravel_http_http_response_test(): Awaitable<void> {
    await (new HttpResponseTest())->run();
}
