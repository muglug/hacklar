namespace Hacklar\Test\Laravel\Integration\Http;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Cache\{ArrayStore, RateLimiter, Repository};
use type Illuminate\Cache\RateLimiting\Limit;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Exceptions\ThrottleRequestsException;
use type Illuminate\Redis\RedisManager;
use type Illuminate\Routing\Middleware\ThrottleRequestsWithRedis;
use type Illuminate\Testing\TestResponse;

/**
 * Port of laravel/framework
 * tests/Integration/Http/ThrottleRequestsWithRedisTest.php.
 *
 * The middleware is an instance over the test Redis server
 * (TEST_LARAVEL_REDIS=1, make test-redis; otherwise the cases are skipped,
 * as upstream's ifRedisAvailable()). Redis keeps the windows between runs,
 * so each case names its limiter (or prefix) with a random suffix. The
 * windows run on the Redis server's clock, so the decay case does not move
 * time: like upstream it checks the throttled request only when it throws.
 * abort(404) is a Hacklar\HttpError(404).
 *
 * Left out: testConcurrentRequestsCannotExceedTheLimit overrides the
 * synchronous getRedisConnection() to acquire a slot from another
 * "request" first; acquiring is async here, so the override cannot do it.
 */
final class ThrottleRequestsWithRedisTest extends ApplicationTestCase {
    private ?RateLimiter $limiter = null;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return;
        $this->limiter = null;
        await parent::runTest($test);
    }

    private function limiter(): RateLimiter {
        if ($this->limiter is null) {
            $clock = $this->clock();
            $this->limiter = new RateLimiter(
                new Repository(new ArrayStore(false, $clock), shape(), $clock),
                $clock,
            );
        }
        return $this->limiter;
    }

    private function middleware(): ThrottleRequestsWithRedis {
        return new ThrottleRequestsWithRedis(
            $this->limiter(),
            new RedisManager(\App\redis()),
        );
    }

    private static function uniqueName(string $name): string {
        return $name.'-'.\bin2hex(\random_bytes(6));
    }

    private static function header(
        TestResponse $response,
        string $name,
    ): string {
        return $response->baseResponse->headers[$name] ?? '';
    }

    public async function testLockOpensImmediatelyAfterDecay(
    ): Awaitable<void> {
        $this->app()
            ->router()
            ->get('/', async $_ ==> new Response('yes'))
            ->middleware(vec[
                $this->middleware()->with(2, 1, self::uniqueName('decay')),
            ]);

        $response = await $this->withoutExceptionHandling()->get('/');
        self::assertSame('yes', $response->getContent());
        self::assertEquals('2', self::header($response, 'X-RateLimit-Limit'));
        self::assertEquals(
            '1',
            self::header($response, 'X-RateLimit-Remaining'),
        );

        $response = await $this->withoutExceptionHandling()->get('/');
        self::assertSame('yes', $response->getContent());
        self::assertEquals('2', self::header($response, 'X-RateLimit-Limit'));
        self::assertEquals(
            '0',
            self::header($response, 'X-RateLimit-Remaining'),
        );

        try {
            await $this->withoutExceptionHandling()->get('/');
        } catch (\Throwable $e) {
            self::assertInstanceOf(ThrottleRequestsException::class, $e);
            $e = $e as ThrottleRequestsException;
            self::assertEquals(429, $e->getStatusCode());
            $headers = $e->getHeaders();
            self::assertEquals('2', $headers['X-RateLimit-Limit'] ?? null);
            self::assertEquals('0', $headers['X-RateLimit-Remaining'] ?? null);
        }
    }

    public async function testItCanThrottleBasedOnResponse(): Awaitable<void> {
        $name = self::uniqueName('throttle-not-found');
        $this->limiter()->for(
            $name,
            (mixed ...$_) ==> Limit::perMinute(1)
                ->after($response ==> $response->status() === 404),
        );
        $this->app()
            ->router()
            ->get('/', async (Request $request) ==> {
                if ($request->query('status') === '404')
                    throw new \Hacklar\HttpError(404, 'Not Found');
                return new Response('ok');
            })
            ->middleware(vec[$this->middleware()->using($name)]);

        // Non-matching responses should not count toward the limit.
        (await $this->get('?status=200'))->assertOk();
        (await $this->get('?status=200'))->assertOk();
        (await $this->get('?status=200'))->assertOk();

        // A matching response should count and exhaust the limit.
        (await $this->get('?status=404'))->assertNotFound();

        // Now throttled — even non-matching requests are blocked.
        (await $this->get('?status=200'))->assertTooManyRequests();
        (await $this->get('?status=404'))->assertTooManyRequests();
    }

    public async function testItReturnsRemainingAttemptsHeaderWhenResponseIsNotCounted(
    ): Awaitable<void> {
        $name = self::uniqueName('throttle-not-found');
        $this->limiter()->for(
            $name,
            (mixed ...$_) ==> Limit::perMinute(5)
                ->after($response ==> $response->status() === 404),
        );
        $this->app()
            ->router()
            ->get('/', async $_ ==> new Response('ok'))
            ->middleware(vec[$this->middleware()->using($name)]);

        (await $this->get('/'))
            ->assertOk()
            ->assertHeader('X-RateLimit-Limit', '5')
            ->assertHeader('X-RateLimit-Remaining', '5');
    }

    public async function testItReturnsConfiguredResponseWhenUsingAfterLimit(
    ): Awaitable<void> {
        $name = self::uniqueName('throttle-not-found');
        $this->limiter()->for(
            $name,
            (mixed ...$_) ==> Limit::perMinute(1)
                ->after($response ==> $response->status() === 404)
                ->response(($_, $_) ==> new Response('ah ah ah', 429)),
        );
        $this->app()
            ->router()
            ->get('/', async $_ ==> {
                throw new \Hacklar\HttpError(404, 'Not Found');
            })
            ->middleware(vec[$this->middleware()->using($name)]);

        (await $this->get('/'))->assertNotFound();
        (await $this->get('/'))
            ->assertTooManyRequests()
            ->assertContent('ah ah ah');
    }
}

<<__EntryPoint>>
async function laravel_integration_http_throttle_requests_with_redis_test(
): Awaitable<void> {
    await (new ThrottleRequestsWithRedisTest())->run();
}
