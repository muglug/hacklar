namespace Hacklar\Test;

use namespace HH\Lib\{C, Dict, SecureRandom, Vec};
use type HH\Lib\Ref;
use type Illuminate\Cache\{RateLimiter, RedisStore, Repository};
use type Illuminate\Cache\RateLimiting\Limit;
use type Illuminate\Contracts\Redis\LimiterTimeoutException;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Redis\Limiters\DurationLimiter;
use type Illuminate\Redis\RedisManager;
use type Illuminate\Routing\Middleware\ThrottleRequestsWithRedis;

<<__EntryPoint>>
async function redis_throttle_test(): Awaitable<void> {
    $prefix = \App\setting('REDIS_PREFIX', 'larahack:').
        'throttle-tests:'.
        SecureRandom\string(20, '0123456789abcdef').
        ':';
    $redis = \App\redis($prefix);
    await duration_limiter_contract($redis);
    await redis_throttle_contract($redis);
    echo "Redis throttle OK\n";
}

async function duration_limiter_contract(
    \Illuminate\Redis\Connections\Connection $redis,
): Awaitable<void> {
    $key = $redis->key('duration-limiter', 'slots');
    $window = new DurationLimiter($redis, 'slots', 2, 20);
    $tooMany = await $window->tooManyAttempts();
    $unopened = await $redis->command(vec['PTTL', $key]);
    invariant(
        !$tooMany && $window->remaining === 2 && $unopened === -2,
        'Checking an unused key leaves its window unopened',
    );

    invariant(await $window->acquire(), 'Acquire the first slot');
    $reset = $window->decaysAt;
    $ttl = (await $redis->command(vec['PTTL', $key])) as int;
    $tooMany = await $window->tooManyAttempts();
    invariant(
        !$tooMany &&
            $window->remaining === 1 &&
            $window->decaysAt === $reset &&
            $ttl > 0,
        'Read remaining slots without consuming a slot',
    );
    invariant(
        await $window->acquire() && $window->remaining === 0,
        'Acquire the last slot',
    );
    $acquired = await $window->acquire();
    $tooMany = await $window->tooManyAttempts();
    $newTtl = (await $redis->command(vec['PTTL', $key])) as int;
    invariant(
        !$acquired &&
            $tooMany &&
            $window->decaysAt === $reset &&
            $newTtl <= $ttl,
        'Admission stops at capacity and demand does not move the deadline',
    );
    await $window->clear();
    invariant(
        await $redis->command(vec['PTTL', $key]) === -2,
        'Clear removes the active window',
    );
    invariant(await $window->acquire(), 'Acquire a slot after clearing');
    await $window->clear();

    $expiring = new DurationLimiter($redis, 'expires', 1, 1);
    invariant(await $expiring->block(0), 'Start a one-second window');
    invariant(!await $expiring->acquire(), 'A peer cannot take the same slot');
    $runs = new Ref(0);
    $callback = async () ==> {
        await \HH\Asio\usleep(1000);
        $runs->value++;
        return 'acquired';
    };
    try {
        await $expiring->blockWith(0, $callback);
        invariant_violation('Expected a limiter timeout');
    } catch (LimiterTimeoutException $_error) {
        invariant($runs->value === 0, 'A timeout skips the callback');
    }
    $result = await $expiring->blockWith(4, $callback, 50);
    invariant(
        $result === 'acquired' &&
            $runs->value === 1 &&
            $expiring->remaining === 0,
        'Blocking waits for the next slot and runs its callback once',
    );
    await $expiring->clear();
}

async function redis_throttle_contract(
    \Illuminate\Redis\Connections\Connection $redis,
): Awaitable<void> {
    $rate = new RateLimiter(
        new Repository(new RedisStore(new RedisManager($redis))),
        new \Hacklar\Clock('UTC', 200),
    );
    $throttle = new ThrottleRequestsWithRedis($rate, new RedisManager($redis));
    $rate->for(
        'responses',
        (mixed ...$_args) ==> vec[
            Limit::perSecond(5, 30)->by('before'),
            Limit::perSecond(1, 30)->by('after')
                ->after($response ==> $response->status >= 400)
                ->response(
                    ($request, $headers) ==> new Response(
                        'blocked '.$request->path,
                        429,
                        Dict\map($headers, $value ==> (string)$value),
                    ),
                ),
        ],
    );
    $rate->for('direct', (mixed ...$_args) ==> new Response('direct', 418));
    $rate->for('unlimited', (mixed ...$_args) ==> Limit::none());

    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->named(
            \Hacklar\Method::GET,
            'redis.throttle.admission',
            '/parallel',
            async $_request ==> {
                await \HH\Asio\usleep(50000);
                return new Response('admitted', 200);
            },
            vec[$throttle->with(3, 0.5, 'parallel:')],
        );
        $router->named(
            \Hacklar\Method::GET,
            'redis.throttle.responses',
            '/responses',
            async $request ==> {
                if (($request->query['throw'] ?? null) === true) {
                    throw new \RuntimeException('controller failure');
                }
                return new Response(
                    'handled',
                    ($request->query['fail'] ?? null) === true ? 422 : 200,
                );
            },
            vec[$throttle->using('responses')],
        );
        $router->named(
            \Hacklar\Method::GET,
            'redis.throttle.direct',
            '/direct',
            async $_request ==> new Response('next', 200),
            vec[$throttle->using('direct')],
        );
        $router->named(
            \Hacklar\Method::GET,
            'redis.throttle.unlimited',
            '/unlimited',
            async $_request ==> new Response('', 204),
            vec[$throttle->using('unlimited')],
        );
    })
        ->create();

    $responses = await Vec\map_async(
        Vec\range(1, 12),
        async $index ==> {
            $request = new Request('GET', '/parallel');
            $request->remoteAddress = '203.0.113.'.(string)$index;
            $request->setRequestUser('one-user', 'authenticated');
            return await $app->handle($request);
        },
    );
    $admitted = Vec\filter($responses, $response ==> $response->status === 200);
    $rejected = Vec\filter($responses, $response ==> $response->status === 429);
    $remaining = Vec\sort(Vec\map(
        $admitted,
        $response ==> $response->headers['X-RateLimit-Remaining'] ?? '',
    ));
    invariant(
        $remaining === vec['0', '1', '2'] && C\count($rejected) === 9,
        'Concurrent requests for one principal admit exactly three local results',
    );
    foreach ($rejected as $response) {
        invariant(
            ($response->headers['X-RateLimit-Limit'] ?? null) === '3' &&
                ($response->headers['X-RateLimit-Remaining'] ?? null) === '0' &&
                (int)($response->headers['Retry-After'] ?? '0') > 0 &&
                (int)($response->headers['X-RateLimit-Reset'] ?? '0') > \time(),
            'Rejected requests receive retry headers from the Redis window',
        );
    }
    $other = new Request('GET', '/parallel');
    $other->setRequestUser('another-user', 'authenticated');
    invariant(
        (await $app->handle($other))->status === 200,
        'Different principals receive independent windows',
    );

    $request = new Request('GET', '/responses');
    $afterKey = \hash('md5', 'responsesafter') as string;
    $afterRedisKey = $redis->key('duration-limiter', $afterKey);
    $success = await $app->handle($request);
    $afterSuccess = await $redis->command(vec['PTTL', $afterRedisKey]);
    invariant(
        $success->status === 200 &&
            ($success->headers['X-RateLimit-Limit'] ?? null) === '1' &&
            ($success->headers['X-RateLimit-Remaining'] ?? null) === '1' &&
            $afterSuccess === -2,
        'A nonmatching response leaves the deferred limiter unopened',
    );
    $request->query['throw'] = true;
    $exception = await $app->handle($request);
    $afterException = await $redis->command(vec['PTTL', $afterRedisKey]);
    // The routing pipeline renders the exception, so the middleware sees
    // the 500 response and charges the matching deferred limiter, as in
    // Laravel.
    invariant(
        $exception->status === 500 &&
            $afterException is int &&
            $afterException > 0,
        'A rendered exception charges a matching deferred limiter',
    );
    await $redis->command(vec['DEL', $afterRedisKey]);
    $request->query['throw'] = false;
    $request->query['fail'] = true;
    $failure = await $app->handle($request);
    $denied = await $app->handle($request);
    $beforeKey = \hash('md5', 'responsesbefore') as string;
    $before = new DurationLimiter($redis, $beforeKey, 5, 30);
    $beforeExhausted = await $before->tooManyAttempts();
    $cacheAttempts = await $rate->attempts($beforeKey);
    invariant(
        $failure->status === 422 &&
            ($failure->headers['X-RateLimit-Remaining'] ?? null) === '0' &&
            $denied->status === 429 &&
            $denied->body === 'blocked /responses' &&
            (int)($denied->headers['Retry-After'] ?? '0') > 0 &&
            !$beforeExhausted &&
            $before->remaining === 1 &&
            $cacheAttempts === 0,
        'Redis checks stack order and charges only matching deferred responses',
    );

    $direct = await $app->handle(new Request('GET', '/direct'));
    $unlimited = await $app->handle(new Request('GET', '/unlimited'));
    invariant(
        $direct->status === 418 &&
            $direct->body === 'direct' &&
            $unlimited->status === 204 &&
            !C\contains_key($unlimited->headers, 'X-RateLimit-Limit'),
        'Direct responses and unlimited limits reuse named limiter resolution',
    );
}
