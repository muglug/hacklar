namespace Hacklar\Test\Laravel\Foundation\Configuration;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\{Handler, Middleware as MiddlewareClosure};
use type Illuminate\Cookie\Middleware\EncryptCookies;
use type Illuminate\Encryption\Encrypter;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Configuration\Middleware;
use type Illuminate\Foundation\Http\Middleware\{
    ConvertEmptyStringsToNull,
    PreventRequestForgery,
    PreventRequestsDuringMaintenance,
    TrimStrings,
};
use type Illuminate\Http\Middleware\TrustHosts;
use type Illuminate\Http\{Request, Response};

/**
 * Port of laravel/framework tests/Foundation/Configuration/MiddlewareTest.php.
 *
 * Middleware are closures here, so the named middleware upstream lists as
 * class strings are distinct closures compared by identity. TrimStrings
 * takes its skip callbacks through trimStrings(skipWhen:) rather than
 * mixed into except, and each request is built with merge() rather than
 * a Symfony request. TrustHosts is final; the application URL
 * (http://laravel.test) yields the same patterns the upstream subclass
 * hard-codes. The web() replacement is a list of (search, replacement)
 * pairs, as Hack dicts cannot key on closures.
 *
 * testThrottleApi is a Hack addition for throttleApi(): Laravel only
 * reads the api group's throttle:api string through the kernel.
 *
 * Left out: testTrustProxies and testTrustHeaders (they read TrustProxies'
 * protected proxies()/headers() through reflection; TrustProxiesTest
 * covers the behaviour), the redirect-callback cases
 * testRedirectUsersToDoesNotOverwriteRedirectGuestsTo and
 * testRedirectGuestsToNullRegistersNullCallback (they read private static
 * properties through reflection), and the originOnly/allowSameSite
 * static-property reads of testPreventRequestForgery.
 * testPreventRequestsDuringMaintenance checks getExcludedPaths(), which
 * the protected inExceptArray() reads.
 */
final class MiddlewareTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        ConvertEmptyStringsToNull::flushState();
        EncryptCookies::flushState();
        PreventRequestForgery::flushState();
        PreventRequestsDuringMaintenance::flushState();
        TrimStrings::flushState();
        TrustHosts::flushState();
    }

    private static function named(): MiddlewareClosure {
        return async (Request $request, Handler $next) ==>
            await $next($request);
    }

    private static async function handled(
        (function(Request, Handler): Awaitable<Response>) $middleware,
        dict<string, mixed> $input,
    ): Awaitable<Request> {
        $request = new Request('GET', '/');
        $request->merge($input);
        $seen = new \HH\Lib\Ref($request);
        await $middleware($request, async $req ==> {
            $seen->value = $req;
            return new Response('', 200);
        });
        return $seen->value;
    }

    public async function testConvertEmptyStringsToNull(): Awaitable<void> {
        $configuration = new Middleware();
        $middleware = new ConvertEmptyStringsToNull();
        $handle = (Request $r, Handler $n) ==> $middleware->handle($r, $n);

        $configuration->convertEmptyStringsToNull(vec[
            (Request $request) ==> $request->has('skip-all-1'),
            (Request $request) ==> $request->has('skip-all-2'),
        ]);

        $request =
            await self::handled($handle, dict['aaa' => '  123  ', 'bbb' => '']);
        self::assertSame('  123  ', $request->input('aaa'));
        self::assertNull($request->input('bbb'));

        $request = await self::handled(
            $handle,
            dict['aaa' => '  123  ', 'bbb' => '', 'skip-all-1' => 'true'],
        );
        self::assertSame('  123  ', $request->input('aaa'));
        self::assertSame('', $request->input('bbb'));

        $request = await self::handled(
            $handle,
            dict['aaa' => '  123  ', 'bbb' => '', 'skip-all-2' => 'true'],
        );
        self::assertSame('  123  ', $request->input('aaa'));
        self::assertSame('', $request->input('bbb'));
    }

    public async function testTrimStrings(): Awaitable<void> {
        $configuration = new Middleware();
        $middleware = new TrimStrings();
        $handle = (Request $r, Handler $n) ==> $middleware->handle($r, $n);

        $configuration->trimStrings(
            vec['aaa'],
            vec[(Request $request) ==> $request->has('skip-all')],
        );

        $request = await self::handled(
            $handle,
            dict['aaa' => '  123  ', 'bbb' => '  456  ', 'ccc' => '  789  '],
        );
        self::assertSame('  123  ', $request->input('aaa'));
        self::assertSame('456', $request->input('bbb'));
        self::assertSame('789', $request->input('ccc'));

        $request = await self::handled($handle, dict[
            'aaa' => '  123  ',
            'bbb' => '  456  ',
            'ccc' => '  789  ',
            'skip-all' => true,
        ]);
        self::assertSame('  123  ', $request->input('aaa'));
        self::assertSame('  456  ', $request->input('bbb'));
        self::assertSame('  789  ', $request->input('ccc'));
    }

    public function testTrustHosts(): void {
        $app = new Application((string)\sys_get_temp_dir());
        $configuration = new Middleware();
        $middleware = new TrustHosts($app, 'http://laravel.test');

        $all = '^(.+\.)?laravel\.test$';

        self::assertEquals(vec[$all], $middleware->hosts());

        $configuration->trustHosts();
        self::assertEquals(vec[$all], $middleware->hosts());

        $configuration->trustHosts(vec['my.test']);
        self::assertEquals(vec['my.test', $all], $middleware->hosts());

        $configuration->trustHosts(() ==> vec['my.test']);
        self::assertEquals(vec['my.test', $all], $middleware->hosts());

        $configuration->trustHosts(vec['my.test'], false);
        self::assertEquals(vec['my.test'], $middleware->hosts());

        $configuration->trustHosts(() ==> vec['my.test'], false);
        self::assertEquals(vec['my.test'], $middleware->hosts());

        $configuration->trustHosts(vec[]);
        self::assertEquals(vec[$all], $middleware->hosts());

        $configuration->trustHosts(() ==> vec[]);
        self::assertEquals(vec[$all], $middleware->hosts());

        $configuration->trustHosts(vec[], false);
        self::assertSame(vec[], $middleware->hosts());

        $configuration->trustHosts(() ==> vec[], false);
        self::assertSame(vec[], $middleware->hosts());

        $configuration->trustHosts(null, false);
        self::assertEquals(vec['^laravel\.test$'], $middleware->hosts());

        $configuration->trustHosts();
        self::assertEquals(vec[$all], $middleware->hosts());
    }

    public function testEncryptCookies(): void {
        $configuration = new Middleware();
        $encrypter = new Encrypter(\HH\Lib\Str\repeat('a', 16));
        $middleware = new EncryptCookies($encrypter);

        self::assertFalse($middleware->isDisabled('aaa'));
        self::assertFalse($middleware->isDisabled('bbb'));

        $configuration->encryptCookies(vec['aaa', 'bbb']);

        self::assertTrue($middleware->isDisabled('aaa'));
        self::assertTrue($middleware->isDisabled('bbb'));
    }

    public function testPreventRequestsDuringMaintenance(): void {
        $configuration = new Middleware();
        $middleware = new PreventRequestsDuringMaintenance(
            new Application((string)\sys_get_temp_dir()),
        );

        self::assertSame(vec[], $middleware->getExcludedPaths());

        $configuration->preventRequestsDuringMaintenance(vec['metrics/*']);
        self::assertSame(vec['metrics/*'], $middleware->getExcludedPaths());
    }

    public function testPreventRequestForgery(): void {
        $configuration = new Middleware();
        $middleware = new PreventRequestForgery();

        self::assertSame(vec[], $middleware->getExcludedPaths());

        $configuration->preventRequestForgery(
            vec['/webhook', '/api/*'],
            true,
            true,
        );

        self::assertSame(
            vec['/webhook', '/api/*'],
            $middleware->getExcludedPaths(),
        );
    }

    public function testReplace(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $replaced = self::named();

        $middleware->use(vec[$first, $second]);
        $middleware->replace($first, $replaced);

        self::assertSame(
            vec[$replaced, $second],
            $middleware->getGlobalMiddleware(),
        );
    }

    public function testReplaceWithArray(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $third = self::named();
        $after = self::named();
        $before = self::named();

        $middleware->use(vec[$first, $second, $third]);
        $middleware->replace($first, vec[$first, $after]);
        $middleware->replace($third, vec[$before, $third]);

        self::assertSame(
            vec[$first, $after, $second, $before, $third],
            $middleware->getGlobalMiddleware(),
        );
    }

    public function testReplaceDefaultMiddlewareWithArray(): void {
        $trustProxies = self::named();
        $other = self::named();
        $after = self::named();
        $middleware = new Middleware(vec[$other, $trustProxies]);

        $middleware->replace($trustProxies, vec[$trustProxies, $after]);

        $global = $middleware->getGlobalMiddleware();
        $index = C\find_key($global, $m ==> $m === $trustProxies);
        self::assertNotNull($index);
        self::assertSame($after, $global[($index as int) + 1]);
    }

    public function testReplaceMissingMiddlewareWithArray(): void {
        $middleware = new Middleware();
        $first = self::named();
        $missing = self::named();

        $middleware->use(vec[$first]);
        $middleware->replace($missing, vec[$missing, self::named()]);

        self::assertSame(vec[$first], $middleware->getGlobalMiddleware());
    }

    public function testRemoveReplacedMiddleware(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $after = self::named();

        $middleware->use(vec[$first, $second]);
        $middleware->replace($first, vec[$first, $after]);
        $middleware->remove($first);

        self::assertSame(
            vec[$after, $second],
            $middleware->getGlobalMiddleware(),
        );
    }

    public async function testThrottleApi(): Awaitable<void> {
        $middleware = new Middleware();
        self::assertFalse(
            C\contains_key($middleware->getMiddlewareGroups(), 'api'),
        );

        $after = self::named();
        $middleware->throttleApi('api')->appendToGroup('api', $after);
        $api = $middleware->getMiddlewareGroups()['api'] ?? vec[];
        self::assertCount(2, $api);
        self::assertSame($after, $api[1]);

        $limiter = new \Illuminate\Cache\RateLimiter(
            new \Illuminate\Cache\Repository(
                new \Illuminate\Cache\ArrayStore(),
            ),
        );
        $limiter->for(
            'api',
            (mixed ...$_) ==>
                \Illuminate\Cache\RateLimiting\Limit::perMinute(1),
        );
        \Illuminate\Support\Facades\RateLimiter::swap($limiter);
        $throttle = $api[0];
        invariant(!($throttle is \Hacklar\MiddlewareReference), 'an entry');
        invariant(!($throttle is \Hacklar\TerminableMiddleware), 'a closure');
        $next = async (Request $_) ==> new Response('ok', 200);
        try {
            $response = await $throttle(new Request('GET', '/'), $next);
            self::assertSame(200, $response->status());
            $thrown = null;
            try {
                await $throttle(new Request('GET', '/'), $next);
            } catch (\Illuminate\Http\Exceptions\ThrottleRequestsException $e) {
                $thrown = $e;
            }
            self::assertNotNull($thrown);
        } finally {
            \Illuminate\Support\Facades\RateLimiter::clearResolvedInstance();
        }

        $defined = new Middleware();
        $defined->throttleApi()->group('api', vec[$after]);
        self::assertSame(
            vec[$after],
            $defined->getMiddlewareGroups()['api'] ?? null,
        );
    }

    public function testReplaceInGroup(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $replaced = self::named();

        $middleware->group('custom', vec[$first, $second]);
        $middleware->replaceInGroup('custom', $first, $replaced);

        self::assertSame(
            vec[$replaced, $second],
            $middleware->getMiddlewareGroups()['custom'] ?? null,
        );
    }

    public function testReplaceInGroupWithArray(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $before = self::named();
        $after = self::named();

        $middleware->group('custom', vec[$first, $second]);
        $middleware->replaceInGroup(
            'custom',
            $first,
            vec[$before, $first, $after],
        );

        self::assertSame(
            vec[$before, $first, $after, $second],
            $middleware->getMiddlewareGroups()['custom'] ?? null,
        );
    }

    public function testReplaceInWebGroupWithArray(): void {
        $middleware = new Middleware();
        $startSession = self::named();
        $after = self::named();
        $middleware->group(
            'web',
            vec[self::named(), $startSession, self::named()],
        );

        $middleware->web(
            vec[],
            vec[],
            vec[],
            vec[tuple($startSession, vec[$startSession, $after])],
        );

        $web = $middleware->getMiddlewareGroups()['web'] ?? vec[];
        $index = C\find_key($web, $m ==> $m === $startSession);
        self::assertNotNull($index);
        self::assertSame($after, $web[($index as int) + 1]);
    }

    public function testInsertBefore(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $before = self::named();
        $anotherBefore = self::named();

        $middleware->use(vec[$first, $second]);
        $middleware->insertBefore($second, vec[$before, $anotherBefore]);

        self::assertSame(
            vec[$first, $before, $anotherBefore, $second],
            $middleware->getGlobalMiddleware(),
        );
    }

    public function testInsertAfter(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $after = self::named();

        $middleware->use(vec[$first, $second]);
        $middleware->insertAfter($first, $after);

        self::assertSame(
            vec[$first, $after, $second],
            $middleware->getGlobalMiddleware(),
        );
    }

    public function testInsertBeforeInGroup(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $before = self::named();
        $anotherBefore = self::named();

        $middleware->group('custom', vec[$first, $second]);
        $middleware->insertBeforeInGroup(
            'custom',
            $second,
            vec[$before, $anotherBefore],
        );

        self::assertSame(
            vec[$first, $before, $anotherBefore, $second],
            $middleware->getMiddlewareGroups()['custom'] ?? null,
        );
    }

    public function testInsertAfterInGroup(): void {
        $middleware = new Middleware();
        $first = self::named();
        $second = self::named();
        $after = self::named();

        $middleware->group('custom', vec[$first, $second]);
        $middleware->insertAfterInGroup('custom', $first, $after);

        self::assertSame(
            vec[$first, $after, $second],
            $middleware->getMiddlewareGroups()['custom'] ?? null,
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_configuration_middleware_test(
): Awaitable<void> {
    await (new MiddlewareTest())->run();
}
