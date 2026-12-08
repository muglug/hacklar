namespace Hacklar\Test\Laravel\Cookie\Middleware;

use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Http\Cookie;
use type Illuminate\Cookie\{CookieJar, CookieValuePrefix};
use type Illuminate\Cookie\Middleware\{
    AddQueuedCookiesToResponse,
    EncryptCookies,
};
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Illuminate\Testing\TestResponse;

/**
 * Port of laravel/framework tests/Cookie/Middleware/EncryptCookiesTest.php.
 *
 * The middleware classes are instances given to the route: the
 * EncryptCookiesTestMiddleware subclass's $except is the constructor's
 * except list, and AddQueuedCookiesToResponseTestMiddleware is
 * AddQueuedCookiesToResponse over a jar holding the five cookies. The
 * controller actions are route handlers. Responses keep cookies as
 * Set-Cookie lines, read back through TestResponse's cookies().
 *
 * Request cookies are a flat string map in Hack (PHP's parsing of
 * name[key] cookies into nested arrays does not happen), so
 * testCookieDecryption sends the array cookies under their bracketed names
 * and checks them decrypted under the same names.
 */
final class EncryptCookiesTest extends TestCase {
    const string SET_COOKIE_PATH = '/cookie/set';
    const string QUEUE_COOKIE_PATH = '/cookie/queue';

    private Encrypter $encrypter;

    public function __construct() {
        $this->encrypter = new Encrypter(\HH\Lib\Str\repeat('a', 16));
    }

    <<__Override>>
    protected function setUp(): void {
        EncryptCookies::except(vec['globally_unencrypted_cookie']);
    }

    <<__Override>>
    protected function tearDown(): void {
        EncryptCookies::flushState();
    }

    private function middleware(): EncryptCookies {
        return
            new EncryptCookies($this->encrypter, keyset['unencrypted_cookie']);
    }

    private static function cookieNames(): vec<string> {
        return vec[
            'encrypted_cookie',
            'encrypted[array_cookie]',
            'encrypted[nested][array_cookie]',
            'unencrypted_cookie',
            'globally_unencrypted_cookie',
        ];
    }

    public async function testSetCookieEncryption(): Awaitable<void> {
        $router = new Router();
        $router->get(self::SET_COOKIE_PATH, async $_ ==> {
            $response = new Response();
            foreach (self::cookieNames() as $name)
                $response->cookie(new Cookie($name, 'value'));
            return $response;
        })
            ->middleware(vec[
                (
                    Request $request,
                    (function(Request): Awaitable<Response>) $next,
                ) ==> $this->middleware()->handle($request, $next),
            ]);

        $response = await $router->dispatch(
            Request::create(self::SET_COOKIE_PATH, 'GET'),
        );

        self::assertEncryptedCookies((new TestResponse($response))->cookies());
    }

    public async function testQueuedCookieEncryption(): Awaitable<void> {
        $jar = new CookieJar();
        foreach (self::cookieNames() as $name)
            $jar->queue(new Cookie($name, 'value'));
        $queued = new AddQueuedCookiesToResponse($jar);

        $router = new Router();
        $router->get(self::QUEUE_COOKIE_PATH, async $_ ==> new Response())
            ->middleware(vec[
                (
                    Request $request,
                    (function(Request): Awaitable<Response>) $next,
                ) ==> $this->middleware()->handle($request, $next),
                (
                    Request $request,
                    (function(Request): Awaitable<Response>) $next,
                ) ==> $queued->handle($request, $next),
            ]);

        $response = await $router->dispatch(
            Request::create(self::QUEUE_COOKIE_PATH, 'GET'),
        );

        self::assertEncryptedCookies((new TestResponse($response))->cookies());
    }

    private static function assertEncryptedCookies(vec<Cookie> $cookies): void {
        self::assertCount(5, $cookies);
        self::assertSame('encrypted_cookie', $cookies[0]->getName());
        self::assertNotSame('value', $cookies[0]->getValue());
        self::assertSame('encrypted[array_cookie]', $cookies[1]->getName());
        self::assertNotSame('value', $cookies[1]->getValue());
        self::assertSame(
            'encrypted[nested][array_cookie]',
            $cookies[2]->getName(),
        );
        self::assertNotSame('value', $cookies[2]->getValue());
        self::assertSame('unencrypted_cookie', $cookies[3]->getName());
        self::assertSame('value', $cookies[3]->getValue());
        self::assertSame('globally_unencrypted_cookie', $cookies[4]->getName());
        self::assertSame('value', $cookies[4]->getValue());
    }

    private function getEncryptedCookieValue(
        string $key,
        string $value,
    ): string {
        return $this->encrypter->encrypt(
            CookieValuePrefix::create($key, $this->encrypter->getKey()).$value,
            false,
        );
    }

    public async function testCookieDecryption(): Awaitable<void> {
        $cookies = dict[
            'encrypted_cookie' =>
                $this->getEncryptedCookieValue('encrypted_cookie', 'value'),
            'encrypted[array_cookie]' => $this->getEncryptedCookieValue(
                'encrypted[array_cookie]',
                'value',
            ),
            'encrypted[nested][array_cookie]' => $this->getEncryptedCookieValue(
                'encrypted[nested][array_cookie]',
                'value',
            ),
            'unencrypted_cookie' => 'value',
            'globally_unencrypted_cookie' => 'value',
        ];

        await $this->middleware()
            ->handle(
                Request::create('/cookie/read', 'GET', dict[], $cookies),
                async $request ==> {
                    $cookies = $request->cookies;
                    self::assertCount(5, $cookies);
                    self::assertSame(
                        'value',
                        $cookies['encrypted_cookie'] ?? null,
                    );
                    self::assertSame(
                        'value',
                        $cookies['encrypted[array_cookie]'] ?? null,
                    );
                    self::assertSame(
                        'value',
                        $cookies['encrypted[nested][array_cookie]'] ?? null,
                    );
                    self::assertSame(
                        'value',
                        $cookies['unencrypted_cookie'] ?? null,
                    );
                    self::assertSame(
                        'value',
                        $cookies['globally_unencrypted_cookie'] ?? null,
                    );
                    return new Response();
                },
            );
    }
}

<<__EntryPoint>>
async function laravel_cookie_middleware_encrypt_cookies_test(
): Awaitable<void> {
    await (new EncryptCookiesTest())->run();
}
