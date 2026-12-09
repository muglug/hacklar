namespace Hacklar\Test\Laravel\Integration\Http;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type HH\Lib\Ref;
use type Illuminate\Cache\{ArrayStore, RateLimiter, Repository};
use type Illuminate\Cache\RateLimiting\{GlobalLimit, Limit};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Exceptions\ThrottleRequestsException;
use type Illuminate\Routing\Exceptions\MissingRateLimiterException;
use type Illuminate\Routing\Middleware\ThrottleRequests;
use type Illuminate\Testing\TestResponse;

/**
 * Port of laravel/framework tests/Integration/Http/ThrottleRequestsTest.php.
 *
 * The rate limiter keeps its attempts in an array cache on the
 * application's Hacklar\Clock, which travelTo() sets where Laravel calls
 * Carbon::setTestNow(). The middleware is an instance:
 * ThrottleRequests::using() and with() are its using() and with() methods.
 * abort(404) is a Hacklar\HttpError(404). Like upstream, the cases that
 * expect a ThrottleRequestsException only check it when one is thrown.
 *
 * Left out:
 * - testItCanGenerateDefinitionViaStaticMethod: using() and with() return
 *   middleware closures, not "class:arguments" strings.
 * - the 'throttle:3,1' alias form of testItCanThrottlePerMinute: there is
 *   no string middleware alias here.
 * - testItFailsIfNamedLimiterDoesNotExistAndAuthenticatedUserDoesNotHaveFallbackProperty,
 *   testItFallbacksToUserPropertyWhenThereIsNoNamedLimiterWhenAuthenticated
 *   and testItFallbacksToUserAccessorWhenThereIsNoNamedLimiterWhenAuthenticated:
 *   reading the limit from a dynamic user property or accessor is magic.
 */
final class ThrottleRequestsTest extends ApplicationTestCase {
    private ?RateLimiter $limiter = null;
    private ?Repository $cache = null;

    <<__Override>>
    protected function setUp(): void {
        parent::setUp();
        $this->limiter = null;
        $this->cache = null;
    }

    private function limiter(): RateLimiter {
        if ($this->limiter is null) {
            $clock = $this->clock();
            $this->cache =
                new Repository(new ArrayStore(false, $clock), shape(), $clock);
            $this->limiter = new RateLimiter($this->cache, $clock);
        }
        return $this->limiter;
    }

    private function middleware(): ThrottleRequests {
        return new ThrottleRequests($this->limiter());
    }

    private function route(
        \HackCompat\Middleware $middleware,
        string $content = 'ok',
    ): void {
        $this->app()
            ->router()
            ->get('/', async $_ ==> new Response($content))
            ->middleware(vec[$middleware]);
    }

    private function at(string $time): void {
        $this->travelTo(
            new \DateTimeImmutable($time, new \DateTimeZone('UTC')),
        );
    }

    private function now(): string {
        return (string)$this->clock()->preciseNow()->format('Y-m-d H:i:s.v');
    }

    private function addMilliseconds(int $milliseconds): void {
        $this->clock()->advanceMicroseconds($milliseconds * 1000);
    }

    private static function header(
        TestResponse $response,
        string $name,
    ): string {
        return $response->baseResponse->headers[$name] ?? '';
    }

    public async function testLockOpensImmediatelyAfterDecay(
    ): Awaitable<void> {
        $this->at('2018-01-01 00:00:00');
        $this->route($this->middleware()->with(2, 1), 'yes');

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

        $this->at('2018-01-01 00:00:58');

        await $this->assertThrottledIfThrown(2, 2);
    }

    public async function testLimitingUsingNamedLimiter(): Awaitable<void> {
        $this->limiter()->for('test', (mixed ...$_) ==> new GlobalLimit(2, 1));
        $this->at('2018-01-01 00:00:00');
        $this->route($this->middleware()->using('test'), 'yes');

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

        $this->at('2018-01-01 00:00:58');

        await $this->assertThrottledIfThrown(2, 2);
    }

    public function perMinuteThrottlingDataSet(): vec<(string)> {
        return vec[tuple('using'), tuple('with')];
    }

    <<\HackCompat\Testing\DataProvider('perMinuteThrottlingDataSet')>>
    public async function testItCanThrottlePerMinute(
        string $form,
    ): Awaitable<void> {
        $this->limiter()->for('test', (mixed ...$_) ==> Limit::perMinute(3));
        $this->route(
            $form === 'using'
                ? $this->middleware()->using('test')
                : $this->middleware()->with(3, 1),
        );

        $this->at('2000-01-01 00:00:00.000');

        // Make 3 requests, each a second apart, that should all be
        // successful.
        for ($i = 0; $i < 3; $i++) {
            self::assertSame('2000-01-01 00:00:0'.$i.'.000', $this->now());

            $response = await $this->get('/');
            $response->assertOk();
            $response->assertContent('ok');
            $response->assertHeader('X-RateLimit-Limit', '3');
            $response->assertHeader(
                'X-RateLimit-Remaining',
                (string)(3 - ($i + 1)),
            );

            $this->addMilliseconds(1000);
        }

        // It is now 3 seconds past and we will make another request that
        // should be rate limited.
        self::assertSame('2000-01-01 00:00:03.000', $this->now());

        $response = await $this->get('/');
        $response->assertStatus(429);
        $response->assertHeader('Retry-After', '57');
        $response->assertHeader(
            'X-RateLimit-Reset',
            (string)($this->clock()->timestamp() + 57),
        );
        $response->assertHeader('X-RateLimit-Limit', '3');
        $response->assertHeader('X-RateLimit-Remaining', '0');

        // We will now make it the very end of the minute, to check
        // boundaries, and make another request that should be rate limited
        // and tell us to try again in 1 second.
        $this->at('2000-01-01 00:00:59.999');

        $response = await $this->get('/');
        $response->assertStatus(429);
        $response->assertHeader('Retry-After', '1');
        $response->assertHeader(
            'X-RateLimit-Reset',
            (string)($this->clock()->timestamp() + 1),
        );
        $response->assertHeader('X-RateLimit-Limit', '3');
        $response->assertHeader('X-RateLimit-Remaining', '0');

        // We now tick over into the next second. We should now be able to
        // make requests again.
        $this->at('2000-01-01 00:01:00.000');

        $response = await $this->get('/');
        $response->assertOk();
    }

    public async function testItCanThrottlePerSecond(): Awaitable<void> {
        $this->limiter()->for('test', (mixed ...$_) ==> Limit::perSecond(3));
        $this->route($this->middleware()->using('test'));

        $this->at('2000-01-01 00:00:00.000');

        // Make 3 requests, each a 100ms apart, that should all be
        // successful.
        for ($i = 0; $i < 3; $i++) {
            self::assertSame('2000-01-01 00:00:00.'.$i.'00', $this->now());

            $response = await $this->get('/');
            $response->assertOk();
            $response->assertContent('ok');
            $response->assertHeader('X-RateLimit-Limit', '3');
            $response->assertHeader(
                'X-RateLimit-Remaining',
                (string)(3 - ($i + 1)),
            );

            $this->addMilliseconds(100);
        }

        // It is now 300 milliseconds past and we will make another request
        // that should be rate limited.
        self::assertSame('2000-01-01 00:00:00.300', $this->now());

        $response = await $this->get('/');
        $response->assertStatus(429);
        $response->assertHeader('Retry-After', '1');
        $response->assertHeader(
            'X-RateLimit-Reset',
            (string)($this->clock()->timestamp() + 1),
        );
        $response->assertHeader('X-RateLimit-Limit', '3');
        $response->assertHeader('X-RateLimit-Remaining', '0');

        // We will now make it the very end of the second, to check
        // boundaries, and make another request that should be rate limited
        // and tell us to try again in 1 second.
        $this->at('2000-01-01 00:00:00.999');

        $response = await $this->get('/');
        $response->assertHeader('Retry-After', '1');
        $response->assertHeader(
            'X-RateLimit-Reset',
            (string)($this->clock()->timestamp() + 1),
        );
        $response->assertHeader('X-RateLimit-Limit', '3');
        $response->assertHeader('X-RateLimit-Remaining', '0');

        // We now tick over into the next second. We should now be able to
        // make requests again.
        $this->at('2000-01-01 00:00:01.000');

        $response = await $this->get('/');
        $response->assertOk();
    }

    public async function testItCanCombineRateLimitsWithoutSpecifyingUniqueKeys(
    ): Awaitable<void> {
        $this->limiter()
            ->for(
                'test',
                (mixed ...$_) ==> vec[Limit::perSecond(3), Limit::perMinute(5)],
            );
        $this->route($this->middleware()->using('test'));

        $this->at('2000-01-01 00:00:00.000');

        // Make 3 requests, each a 100ms apart, that should all be
        // successful.
        for ($i = 0; $i < 3; $i++) {
            self::assertSame('2000-01-01 00:00:00.'.$i.'00', $this->now());

            $response = await $this->get('/');
            $response->assertOk();
            $response->assertContent('ok');

            $this->addMilliseconds(100);
        }

        // It is now 300 milliseconds past and we will make another request
        // that should be rate limited.
        self::assertSame('2000-01-01 00:00:00.300', $this->now());

        $response = await $this->get('/');
        $response->assertStatus(429);
        $response->assertHeader('Retry-After', '1');
        $response->assertHeader(
            'X-RateLimit-Reset',
            (string)($this->clock()->timestamp() + 1),
        );
        $response->assertHeader('X-RateLimit-Limit', '3');
        $response->assertHeader('X-RateLimit-Remaining', '0');

        // We will now make it the very end of the second, to check
        // boundaries, and make another request that should be rate limited
        // and tell us to try again in 1 second.
        $this->at('2000-01-01 00:00:00.999');

        $response = await $this->get('/');
        $response->assertHeader('Retry-After', '1');
        $response->assertHeader(
            'X-RateLimit-Reset',
            (string)($this->clock()->timestamp() + 1),
        );
        $response->assertHeader('X-RateLimit-Limit', '3');
        $response->assertHeader('X-RateLimit-Remaining', '0');

        // We now tick over into the next second. We should now be able to
        // make another two requests before the per minute rate limit kicks
        // in.
        $this->at('2000-01-01 00:00:01.000');

        for ($i = 0; $i < 2; $i++) {
            self::assertSame('2000-01-01 00:00:01.'.$i.'00', $this->now());

            $response = await $this->get('/');
            $response->assertOk();
            $response->assertContent('ok');

            $this->addMilliseconds(100);
        }

        // The per minute rate limiter should now fail.
        self::assertSame('2000-01-01 00:00:01.200', $this->now());

        $response = await $this->get('/');
        $response->assertStatus(429);
        $response->assertHeader('Retry-After', '59');
        $response->assertHeader(
            'X-RateLimit-Reset',
            (string)($this->clock()->timestamp() + 59),
        );
        $response->assertHeader('X-RateLimit-Limit', '5');
        $response->assertHeader('X-RateLimit-Remaining', '0');
    }

    public async function testItFailsIfNamedLimiterDoesNotExist(
    ): Awaitable<void> {
        $this->route($this->middleware()->using('test'));

        await self::assertThrowsAsync(
            MissingRateLimiterException::class,
            () ==> $this->withoutExceptionHandling()->get('/'),
            'Rate limiter [test] is not defined.',
        );
    }

    public async function testMultipleDistinctKeysDoNotOverThrottle(
    ): Awaitable<void> {
        $this->limiter()->for(
            'test',
            (mixed ...$_) ==> vec[
                Limit::perMinute(3)->by('minute-key'),
                Limit::perSecond(1)->by('second-key'),
                Limit::perDay(4)->by('day-key'),
            ],
        );
        $this->route($this->middleware()->using('test'));

        // Running 2 requests in a single second is not allowed.
        $this->at('2000-01-01 00:00:00.000');
        (await $this->get('/'))->assertOk();
        (await $this->get('/'))->assertStatus(429);

        // After a second, the per-second limit should resets.
        $this->at('2000-01-01 00:00:01.000');
        (await $this->get('/'))->assertOk();
        (await $this->get('/'))->assertStatus(429);

        // A third request is allowed in the same minute.
        $this->at('2000-01-01 00:00:02.000');
        (await $this->get('/'))->assertOk();

        // A fourth request is not allowed in the same minute.
        $this->at('2000-01-01 00:00:03.000');
        (await $this->get('/'))->assertStatus(429);

        // A fourth request is allowed in the same day, but not a fifth.
        $this->at('2000-01-01 01:00:00.000');
        (await $this->get('/'))->assertOk();
        (await $this->get('/'))->assertStatus(429);

        // The next day, all limits should reset.
        $this->at('2000-01-02 00:01:00.000');
        (await $this->get('/'))->assertOk();
        $this->at('2000-01-02 00:01:01.000');
        (await $this->get('/'))->assertOk();
        $this->at('2000-01-02 00:01:02.000');
        (await $this->get('/'))->assertOk();
        $this->at('2000-01-02 00:01:03.000');
        (await $this->get('/'))->assertStatus(429);
        $this->at('2000-01-02 01:00:00.000');
        (await $this->get('/'))->assertOk();
        (await $this->get('/'))->assertStatus(429);
    }

    public async function testLimitOrderDoesNotAffectBehavior(
    ): Awaitable<void> {
        $this->limiter()->for(
            'test',
            (mixed ...$_) ==> vec[
                Limit::perDay(4)->by('day-key'),
                Limit::perMinute(3)->by('minute-key'),
            ],
        );
        $this->route($this->middleware()->using('test'));

        $this->at('2000-01-01 00:00:00.000');

        // Make 3 requests, each a second apart, that should all be
        // successful.
        for ($i = 0; $i < 3; $i++) {
            (await $this->get('/'))->assertOk();
            $this->addMilliseconds(1000);
        }

        self::assertSame('2000-01-01 00:00:03.000', $this->now());
        (await $this->get('/'))->assertStatus(429);

        // A fourth request is allowed in the same day but not a fifth.
        $this->at('2000-01-01 00:01:00.000');
        (await $this->get('/'))->assertOk();
        (await $this->get('/'))->assertStatus(429);

        // After a day, both limits should reset.
        $this->at('2000-01-02 00:00:00.000');
        (await $this->get('/'))->assertOk();
    }

    public async function testItCanThrottleBasedOnResponse(): Awaitable<void> {
        $this->limiter()->for(
            'throttle-not-found',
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
            ->middleware(vec[$this->middleware()->using('throttle-not-found')]);

        $this->at('2000-01-01 00:00:00');
        (await $this->get('?status=404'))->assertNotFound();
        (await $this->get('?status=404'))->assertTooManyRequests();
        (await $this->get('?status=404'))->assertTooManyRequests();

        $this->at('2000-01-01 00:00:59');
        (await $this->get('?status=404'))->assertTooManyRequests();
        (await $this->get('?status=404'))->assertTooManyRequests();

        $this->at('2000-01-01 00:01:00');
        (await $this->get('?status=404'))->assertNotFound();
        (await $this->get('?status=404'))->assertTooManyRequests();
        (await $this->get('?status=404'))->assertTooManyRequests();

        $this->at('2000-01-01 00:01:59');
        (await $this->get('?status=404'))->assertTooManyRequests();
        (await $this->get('?status=404'))->assertTooManyRequests();

        $this->at('2000-01-01 00:02:00');
        (await $this->get('?status=404'))->assertNotFound();
        (await $this->get('?status=404'))->assertTooManyRequests();
        (await $this->get('?status=404'))->assertTooManyRequests();
    }

    public async function testItDoesNotHitLimiterUntilResponseHasBeenGenerated(
    ): Awaitable<void> {
        ThrottleRequests::shouldHashKeys(false);
        try {
            $this->limiter()->for(
                'throttle-not-found',
                (mixed ...$_) ==> Limit::perMinute(1)
                    ->after($response ==> $response->status() === 404),
            );
            $cache = $this->cache as nonnull;
            $duringRequest = new Ref(null);
            $this->app()
                ->router()
                ->get('/', async $_ ==> {
                    $duringRequest->value = vec[
                        await $cache->get('throttle-not-found:'),
                        await $cache->get('throttle-not-found::timer'),
                    ];
                    throw new \Hacklar\HttpError(404, 'Not Found');
                })
                ->middleware(vec[
                    $this->middleware()->using('throttle-not-found'),
                ]);

            $this->at('2000-01-01 00:00:00');
            (await $this->get('?status=404'))->assertNotFound();

            self::assertSame(vec[null, null], $duringRequest->value);
            self::assertSame(
                vec[1, 946684860],
                vec[
                    await $cache->get('throttle-not-found:'),
                    await $cache->get('throttle-not-found::timer'),
                ],
            );
        } finally {
            ThrottleRequests::shouldHashKeys(true);
        }
    }

    public async function testItReturnsConfiguredResponseWhenUsingAfterLimit(
    ): Awaitable<void> {
        ThrottleRequests::shouldHashKeys(false);
        try {
            $this->limiter()->for(
                'throttle-not-found',
                (mixed ...$_) ==> Limit::perMinute(1)
                    ->after($response ==> $response->status() === 404)
                    ->response(($_, $_) ==> new Response('ah ah ah', 429)),
            );
            $this->app()
                ->router()
                ->get('/', async $_ ==> {
                    throw new \Hacklar\HttpError(404, 'Not Found');
                })
                ->middleware(vec[
                    $this->middleware()->using('throttle-not-found'),
                ]);

            $this->at('2000-01-01 00:00:00');
            (await $this->get('?status=404'))->assertNotFound();
            (await $this->get('?status=404'))
                ->assertTooManyRequests()
                ->assertContent('ah ah ah');
        } finally {
            ThrottleRequests::shouldHashKeys(true);
        }
    }

    // Upstream's try/catch: a throttled request throws the exception with
    // the limit headers.
    private async function assertThrottledIfThrown(
        int $limit,
        int $retryAfter,
    ): Awaitable<void> {
        try {
            await $this->withoutExceptionHandling()->get('/');
        } catch (\Throwable $e) {
            self::assertInstanceOf(ThrottleRequestsException::class, $e);
            $e = $e as ThrottleRequestsException;
            self::assertEquals(429, $e->getStatusCode());
            $headers = $e->getHeaders();
            self::assertEquals(
                (string)$limit,
                $headers['X-RateLimit-Limit'] ?? null,
            );
            self::assertEquals('0', $headers['X-RateLimit-Remaining'] ?? null);
            self::assertEquals(
                (string)$retryAfter,
                $headers['Retry-After'] ?? null,
            );
            self::assertEquals(
                (string)($this->clock()->timestamp() + $retryAfter),
                $headers['X-RateLimit-Reset'] ?? null,
            );
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_http_throttle_requests_test(
): Awaitable<void> {
    await (new ThrottleRequestsTest())->run();
}
