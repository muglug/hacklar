namespace Hacklar\Test\Laravel\Http;

use type HackCompat\Http\Cookie;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Http\{RedirectResponse, Request};
use type Illuminate\Session\{NullSessionHandler, Store};
use type Illuminate\Support\{MessageBag, ViewErrorBag};

/**
 * Port of laravel/framework tests/Http/HttpRedirectResponseTest.php.
 *
 * Headers are the response's public dict, so $response->headers->get()
 * reads the dict, and cookies are read from the Set-Cookie lines the
 * response sends. The Mockery doubles are replaced by a real Store: in
 * testWithOnRedirect, with() is given the keys and values to flash
 * (Laravel's ['name', 'age'] flashes the values under the keys 0 and 1)
 * and the session is checked for both; testFlashingErrorsOnRedirect
 * passes a MessageBag, which is a MessageProvider. enforceSameOrigin's
 * named arguments are passed positionally.
 *
 * Left out: testMagicCall and testMagicCallException, as Hack has no
 * __call; withFoo('bar') is written with('foo', 'bar').
 */
final class HttpRedirectResponseTest extends TestCase {
    public function testToResponseReturnsTheSameInstance(): void {
        $response = new RedirectResponse('foo.bar');

        self::assertSame(
            $response,
            $response->toResponse(Request::create('/')),
        );
    }

    public function testHeaderOnRedirect(): void {
        $response = new RedirectResponse('foo.bar');
        self::assertNull($response->headers['foo'] ?? null);
        $response->header('foo', 'bar');
        self::assertSame('bar', $response->headers['foo'] ?? null);
        $response->header('foo', 'baz', false);
        self::assertSame('bar', $response->headers['foo'] ?? null);
        $response->header('foo', 'baz');
        self::assertSame('baz', $response->headers['foo'] ?? null);
    }

    public function testWithOnRedirect(): void {
        $response = new RedirectResponse('foo.bar');
        $response->setRequest(
            Request::create('/', 'GET', dict['name' => 'Taylor', 'age' => 26]),
        );
        $session = new Store('test', new NullSessionHandler());
        $response->setSession($session);
        $response->with(dict['name' => 'Taylor', 'age' => 26]);

        self::assertSame('Taylor', $session->get('name'));
        self::assertSame(26, $session->get('age'));
        self::assertSame(vec['name', 'age'], $session->get('_flash.new'));
    }

    public function testWithCookieOnRedirect(): void {
        $response = new RedirectResponse('foo.bar');
        self::assertCount(0, self::cookies($response));
        self::assertEquals(
            $response,
            $response->withCookie(new Cookie('foo', 'bar')),
        );
        $cookies = self::cookies($response);
        self::assertCount(1, $cookies);
        self::assertSame('foo=bar', $cookies[0]);
    }

    public function testFragmentIdentifierOnRedirect(): void {
        $response = new RedirectResponse('foo.bar');

        $response->withFragment('foo');
        self::assertSame(
            'foo',
            \parse_url($response->getTargetUrl(), \PHP_URL_FRAGMENT),
        );

        $response->withFragment('#bar');
        self::assertSame(
            'bar',
            \parse_url($response->getTargetUrl(), \PHP_URL_FRAGMENT),
        );

        $response->withoutFragment();
        self::assertNull(
            \parse_url($response->getTargetUrl(), \PHP_URL_FRAGMENT),
        );
    }

    public function testInputOnRedirect(): void {
        $response = new RedirectResponse('foo.bar');
        $response->setRequest(
            Request::create('/', 'GET', dict['name' => 'Taylor', 'age' => 26]),
        );
        $session = new Store('test', new NullSessionHandler());
        $response->setSession($session);
        $response->withInput();

        self::assertSame(
            dict['name' => 'Taylor', 'age' => 26],
            $session->getOldInput(),
        );
        self::assertContains('_old_input', self::flashed($session));
    }

    public function testWithCookies(): void {
        $response = new RedirectResponse('foo.bar');
        $response->setRequest(
            Request::create('/', 'GET', dict['name' => 'Taylor', 'age' => 26]),
        );
        $response->withCookies(vec[new Cookie('name', 'milwad')]);

        self::assertSame('name=milwad', self::cookies($response)[0]);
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

    public function testCanEnforceSameOriginWhenSameOrigin(): void {
        $response = new RedirectResponse('https://example.com/foo/bar');
        $response->setRequest(Request::create('https://example.com/baz/buzz'));
        $response->enforceSameOrigin('fallback');

        self::assertSame(
            'https://example.com/foo/bar',
            $response->getTargetUrl(),
        );
    }

    public function testCanEnforceSameOriginWhenSameOriginAndCustomPort(
    ): void {
        $response = new RedirectResponse('https://example.com:1/foo/bar');
        $response->setRequest(
            Request::create('https://example.com:1/baz/buzz'),
        );
        $response->enforceSameOrigin('fallback');

        self::assertSame(
            'https://example.com:1/foo/bar',
            $response->getTargetUrl(),
        );
    }

    public function testCanEnforceSameOriginWhenNotSameScheme(): void {
        $response = new RedirectResponse('https://example.com/foo/bar');
        $response->setRequest(Request::create('http://example.com/baz/buzz'));
        $response->enforceSameOrigin('fallback');

        self::assertSame('fallback', $response->getTargetUrl());
    }

    public function testCanEnforceSameOriginWhenNotSameHostname(): void {
        $response = new RedirectResponse('https://example.com/foo/bar');
        $response->setRequest(Request::create('https://example2.com/baz/buzz'));
        $response->enforceSameOrigin('fallback');

        self::assertSame('fallback', $response->getTargetUrl());
    }

    public function testCanEnforceSameOriginWhenNotSamePort(): void {
        $response = new RedirectResponse('https://example.com:1/foo/bar');
        $response->setRequest(
            Request::create('https://example.com:2/baz/buzz'),
        );
        $response->enforceSameOrigin('fallback');

        self::assertSame('fallback', $response->getTargetUrl());
    }

    public function testCanEnforceSameOriginWhenNotSameSchemeAndSchemeValidationIsDisabled(
    ): void {
        $response = new RedirectResponse('https://example.com/foo/bar');
        $response->setRequest(Request::create('http://example.com/baz/buzz'));
        $response->enforceSameOrigin('fallback', false);

        self::assertSame(
            'https://example.com/foo/bar',
            $response->getTargetUrl(),
        );
    }

    public function testCanEnforceSameOriginWhenNotSamePortAndPortValidationIsDisabled(
    ): void {
        $response = new RedirectResponse('https://example.com:1/foo/bar');
        $response->setRequest(
            Request::create('https://example.com:2/baz/buzz'),
        );
        $response->enforceSameOrigin('fallback', true, false);

        self::assertSame(
            'https://example.com:1/foo/bar',
            $response->getTargetUrl(),
        );
    }

    <<DataProvider('ambiguousTargetUrlProvider')>>
    public function testEnforceSameOriginRejectsTargetsBrowsersMayResolveToAnotherHost(
        string $url,
    ): void {
        $response = new RedirectResponse('https://example.com');
        $response->setTargetUrl($url);
        $response->setRequest(Request::create('https://example.com/baz/buzz'));
        $response->enforceSameOrigin('fallback');

        self::assertSame('fallback', $response->getTargetUrl());
        self::assertSame('fallback', $response->headers['Location'] ?? null);
    }

    public function ambiguousTargetUrlProvider(): dict<string, vec<string>> {
        return dict[
            'backslash in userinfo' => vec['https://evil.com\\@example.com'],
            'backslash in path' => vec['https://example.com/foo\\bar'],
            'backslashes after scheme' => vec['https:\\\\evil.com'],
            'leading backslashes' => vec['\\\\evil.com'],
            'slash backslash' => vec['/\\evil.com'],
            'tab in authority' => vec["https://evil.com\t@example.com"],
            'newline in authority' => vec["https://evil.com\n@example.com"],
            'leading whitespace' => vec[' https://example.com'],
            'null byte' => vec["https://evil.com\0@example.com"],
        ];
    }

    public function testEnforceSameOriginAllowsPercentEncodedBackslash(): void {
        $response = new RedirectResponse('https://evil.com%5C@example.com/foo');
        $response->setRequest(Request::create('https://example.com/baz/buzz'));
        $response->enforceSameOrigin('fallback');

        self::assertSame(
            'https://evil.com%5C@example.com/foo',
            $response->getTargetUrl(),
        );
    }

    public function testEnforceSameOriginFallsBackWhenTargetCannotBeParsed(
    ): void {
        $response = new RedirectResponse('https://example.com');
        $response->setTargetUrl('https://[invalid');
        $response->setRequest(Request::create('https://example.com/baz/buzz'));
        $response->enforceSameOrigin('fallback');

        self::assertSame('fallback', $response->getTargetUrl());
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

    public function testWithFlashesUnderTheGivenKey(): void {
        $response = new RedirectResponse('foo.bar');
        $session = new Store('test', new NullSessionHandler());
        $response->setSession($session);
        $response->with('foo', 'bar');

        self::assertSame('bar', $session->get('foo'));
        self::assertContains('foo', self::flashed($session));
    }

    // The name=value pair at the start of each Set-Cookie line.
    public static function cookies(
        \Illuminate\Http\Response $response,
    ): vec<string> {
        $lines = vec[];
        $primary = $response->headers['Set-Cookie'] ?? null;
        if ($primary is nonnull) $lines[] = $primary;
        foreach ($response->additionalCookies as $line) {
            $lines[] = $line;
        }
        return \HH\Lib\Vec\map(
            $lines,
            $line ==> \HH\Lib\Str\split($line, ';', 2)[0],
        );
    }

    private static function flashed(Store $session): vec<mixed> {
        $keys = $session->get('_flash.new', vec[]);
        return $keys is vec<_> ? $keys : vec[];
    }
}

<<__EntryPoint>>
async function laravel_http_http_redirect_response_test(): Awaitable<void> {
    await (new HttpRedirectResponseTest())->run();
}
