namespace Hacklar\Test;

use namespace Hacklar;
use type Illuminate\Cache\RateLimiter;
use type Illuminate\Cache\RateLimiting\{GlobalLimit, Limit, Unlimited};
use type Illuminate\Contracts\Cache\Store;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernel;
use type Illuminate\Foundation\{Application, CacheBasedMaintenanceMode};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Queue\{Worker, WorkerOptions};
use type Illuminate\Routing\Exceptions\MissingRateLimiterException;
use type Illuminate\Routing\Middleware\ThrottleRequests;

enum NamedCacheLimiter: string {
    BY_USER = 'by-user';
}

async function cache_contract(
    \Illuminate\Cache\Repository $cache,
): Awaitable<void> {
    concurrent {
        $first = await $cache->add('unique', '', 60);
        $second = await $cache->add('unique', '', 60);
    }
    $pulled = await $cache->pull('unique');
    invariant(
        $first !== $second && $pulled === '',
        'Only one caller added the value',
    );
    invariant((await $cache->pull('unique')) is null, 'Pull deletes');
    invariant(
        (await $cache->remember('miss', 30, async () ==> 'value')) === 'value',
        'Read through',
    );
    invariant(
        (await $cache->remember('miss', 30, async () ==> 'wrong')) === 'value',
        'Cache hit',
    );
    await $cache->add('counter', 0, 30);
    concurrent {
        $a = await $cache->increment('counter');
        $b = await $cache->increment('counter');
    }
    $decremented = await $cache->increment('counter', -1);
    invariant(
        $a is int && $b is int,
        'Existing counters increment successfully',
    );
    invariant($a + $b === 3 && $decremented === 1, 'Atomic signed counters');
    await cache_repository_helpers($cache);
}

async function cache_repository_helpers(
    \Illuminate\Cache\Repository $cache,
): Awaitable<void> {
    $loads = new \HH\Lib\Ref(0);
    $load = async () ==> {
        $loads->value++;
        return 'value '.$loads->value;
    };
    $first = await $cache->flexible('flex', tuple(60, 600), $load);
    $fresh = await $cache->flexible('flex', tuple(60, 600), $load);
    await $cache->put('illuminate:cache:flexible:created:flex', \time() - 120);
    $defer = new \Illuminate\Support\Defer\DeferredCallbackCollection();
    $stale =
        await $cache->flexible('flex', tuple(60, 600), $load, null, $defer);
    $queued = $loads->value;
    await $defer->invoke();
    await $cache->put('illuminate:cache:flexible:created:flex', \time() - 120);
    $inline = await $cache->flexible('flex', tuple(60, 600), $load);
    $refreshed = await $cache->get('flex');
    invariant(
        $first === 'value 1' &&
            $fresh === 'value 1' &&
            $stale === 'value 1' &&
            $queued === 1 &&
            $inline === 'value 2' &&
            $loads->value === 3 &&
            $refreshed === 'value 3',
        'flexible serves stale values while refreshing',
    );
    $store = $cache->getStore();
    invariant(
        $cache->setStore($store)->getStore() === $store &&
            $cache->getDefaultCacheTime() === 3600 &&
            $cache->setDefaultCacheTime(null)->getDefaultCacheTime() is null,
        'Store and default cache time accessors',
    );
    await $cache->offsetSet('offset', 'stored');
    $offsetExists = await $cache->offsetExists('offset');
    $offsetValue = await $cache->offsetGet('offset');
    await $cache->offsetUnset('offset');
    $offsetGone = await $cache->offsetExists('offset');
    invariant(
        $offsetExists && $offsetValue === 'stored' && !$offsetGone,
        'Cache array access reads, writes and forgets',
    );
    $stored = await $cache->putMany(dict['many-a' => 'A', 'many-b' => 'B'], 60);
    $many = await $cache->many(dict['many-a' => 'none', 'many-c' => 'none']);
    $multiple = await $cache->getMultiple(vec['many-b'], 'none');
    invariant(
        $stored &&
            $many === dict['many-a' => 'A', 'many-c' => 'none'] &&
            $multiple === dict['many-b' => 'B'],
        'Many reads and writes several keys',
    );
    $writes = vec[
        await $cache->setMultiple(dict['set-a' => 1], 60),
        await $cache->putMany(dict['forever-a' => true]),
        await $cache->set('set-b', 2.5, 60),
        await $cache->forever('forever-b', '7'),
    ];
    invariant($writes === vec[true, true, true, true], 'Writes succeed');
    $has = await $cache->has('set-a');
    $missing = await $cache->missing('absent');
    invariant($has && $missing, 'has and missing');
    $string = await $cache->string('many-a');
    $integer = await $cache->integer('forever-b');
    $float = await $cache->float('set-b');
    $boolean = await $cache->boolean('forever-a');
    $fallback = await $cache->string('absent', 'default');
    $whole = await $cache->float('set-a');
    $missingInt = await $cache->integer('absent', 3);
    $missingFloat = await $cache->float('absent', 1.5);
    $missingBool = await $cache->boolean('absent', false);
    invariant(
        $string === 'A' &&
            $integer === 7 &&
            $float === 2.5 &&
            $boolean &&
            $fallback === 'default' &&
            $whole === 1.0 &&
            $missingInt === 3 &&
            $missingFloat === 1.5 &&
            !$missingBool,
        'Typed reads accept matching values',
    );
    await $cache->put('array-value', dict['k' => 'v'], 60);
    $array = await $cache->array('array-value');
    $defaultArray = await $cache->array('absent', dict[]);
    invariant(
        $array === dict['k' => 'v'] && $defaultArray === dict[],
        'Array reads return dicts',
    );
    $rejected = false;
    try {
        await $cache->integer('many-a');
    } catch (\InvalidArgumentException $_) {
        $rejected = true;
    }
    invariant($rejected, 'Typed reads reject other values');
    await $cache->forever('counted', 5);
    $down = await $cache->decrement('counted', 2);
    $touched = await $cache->touch('counted', 60);
    $untouched = await $cache->touch('absent', 60);
    invariant($down === 3 && $touched && !$untouched, 'decrement and touch');
    $seared = await $cache->sear('seared', async () ==> 'kept');
    $remembered =
        await $cache->rememberForever('seared', async () ==> 'replaced');
    invariant(
        $seared === 'kept' && $remembered === 'kept',
        'rememberForever keeps the first value',
    );
    $cold = await $cache->rememberWithWarmth('warmth', 60, async () ==> 'w');
    $warm = await $cache->rememberWithWarmth('warmth', 60, async () ==> 'x');
    invariant(
        $cold === tuple('w', false) && $warm === tuple('w', true),
        'rememberWithWarmth reports cache hits',
    );
    $deleted = await $cache->delete('seared');
    $deletedMany = await $cache->deleteMultiple(vec['many-a', 'many-b']);
    $gone = await $cache->many(vec['seared', 'many-a']);
    invariant(
        $deleted &&
            $deletedMany &&
            $gone === dict['seared' => null, 'many-a' => null],
        'delete removes keys',
    );
    await $cache->putMany(dict['flush-a' => 'A', 'flush*b' => 'B'], 60);
    $emptied = await $cache->clear();
    $remaining = await $cache->many(vec['flush-a', 'flush*b']);
    invariant(
        $emptied && $remaining === dict['flush-a' => null, 'flush*b' => null],
        'clear empties the store',
    );
}

async function cache_maintenance_contract(
    \Illuminate\Cache\Repository $cache,
): Awaitable<void> {
    $writer = new CacheBasedMaintenanceMode($cache);
    $reader = new CacheBasedMaintenanceMode($cache);
    $console = Application::configure()
        ->withMaintenanceMode($writer)
        ->create()
        ->get<ConsoleKernel>();
    $app = Application::configure()
        ->withMaintenanceMode($reader)
        ->withRouting(($router, $_services) ==> {
            $router->get('/', async $_ ==> new Response('live', 200));
        })
        ->create();
    $processed = new \HH\Lib\Ref(0);
    $worker = new Worker(
        () ==> $app->isDownForMaintenance(),
        async ($_, $_lane) ==> false,
        async ($_, $_lane) ==> null,
    );
    $jobs = dict[
        'default' => async () ==> {
            $processed->value++;
            return true;
        },
    ];
    await $writer->deactivate();
    invariant(!await $reader->active(), 'No maintenance state initially');
    try {
        $payload = shape('retry' => 45, 'except' => vec['health/*']);
        await $writer->activate($payload);
        $stored = await $cache->get(CacheBasedMaintenanceMode::KEY);
        $loaded = await $reader->data();
        invariant(
            $stored === $payload && $loaded === $payload,
            'Maintenance uses the canonical cache key and keeps option values',
        );
        $down = await $app->handle(new Request('GET', '/'));
        invariant(
            $down->status === 503 &&
                ($down->headers['Retry-After'] ?? '') === '45',
            'An application recognizes maintenance written to its shared store',
        );
        await $worker->runNextJob(
            'cache',
            $jobs,
            new WorkerOptions('default', vec[], 128, null, 0, null),
        );
        invariant(
            $processed->value === 0,
            'Workers await the maintenance check',
        );

        $force = new WorkerOptions('default', vec[], 128, null, 0, null);
        $force->force = true;
        await $worker->runNextJob('cache', $jobs, $force);
        invariant(
            $processed->value === 1,
            'Force permits work during maintenance',
        );

        await $writer->activate(shape());
        $active = await $reader->active();
        $options = await $reader->data();
        invariant(
            $active && $options === shape(),
            'An empty stored configuration still activates maintenance',
        );
        await \Hacklar\Test\Support\artisan($console, vec['up'])
            ->assertSuccessful()
            ->expectsOutputToContain('Application is now live.')
            ->run();
        $live = await $app->handle(new Request('GET', '/'));
        await $worker->runNextJob(
            'cache',
            $jobs,
            new WorkerOptions('default', vec[], 128, null, 0, null),
        );
        invariant(
            $live->body === 'live' && $processed->value === 2,
            'Removing maintenance resumes the HTTP and queue entry points',
        );
    } finally {
        await $writer->deactivate();
    }
}

async function named_rate_limiter_contract(
    \Illuminate\Cache\Repository $cache,
): Awaitable<void> {
    $rate = new RateLimiter($cache);
    invariant($rate->limiter('missing') is null, 'Missing limiter is absent');
    $rate->for(NamedCacheLimiter::BY_USER, (mixed ...$args) ==> {
        $key = ($args[0] as string).':'.($args[1] as string);
        return vec[
            Limit::perSecond(1, 30)->by($key),
            Limit::perMinute(5, 2)->by($key),
            Limit::perHour(10)->by('other'),
        ];
    })
        ->for(7, (mixed ...$_args) ==> Limit::none());

    $byUser = $rate->limiter('by-user') as nonnull;
    $alice = $byUser('tenant', 'alice');
    $bob = $byUser('tenant', 'bob');
    invariant($alice is vec<_> && $bob is vec<_>, 'Expected stacked limits');
    invariant(
        $alice[0]->key === 'tenant:alice:attempts:1:decay:30' &&
            $alice[1]->key === 'tenant:alice:attempts:5:decay:120' &&
            $alice[2]->key === 'other' &&
            $bob[0]->key === 'tenant:bob:attempts:1:decay:30',
        'Duplicate keys preserve their prefix and separate the configured windows',
    );
    await $rate->hit((string)$alice[0]->key, $alice[0]->decaySeconds);
    $fastLimited = await $rate->tooManyAttempts((string)$alice[0]->key, 1);
    $slowLimited = await $rate->tooManyAttempts((string)$alice[1]->key, 5);
    $otherLimited = await $rate->tooManyAttempts((string)$bob[0]->key, 1);
    invariant(
        $fastLimited && !$slowLimited && !$otherLimited,
        'The resolved keys isolate cache counters by window and user',
    );

    $unlimited = $rate->limiter('7') as nonnull;
    $none = $unlimited();
    invariant(
        $none is Unlimited &&
            $none->key === '' &&
            $none->maxAttempts === \PHP_INT_MAX &&
            $none->decaySeconds === 60,
        'Integer names normalize and none returns an unlimited global limit',
    );

    $rate->for('by-user', (mixed ...$_args) ==> new Response('override', 409));
    $replacement = $rate->limiter(NamedCacheLimiter::BY_USER) as nonnull;
    $override = $replacement();
    invariant(
        $override is Response &&
            $override->status === 409 &&
            $byUser('tenant', 'alice') is vec<_>,
        'Re-registration updates later lookups and preserves a resolved callback',
    );

    $rate->for(
        'global',
        (mixed ...$_args) ==> dict[
            'one' => new GlobalLimit(4, 5),
            'two' => Limit::perMinutes(2, 8),
            'three' => Limit::perDay(11, 2)->by('separate'),
        ],
    );
    $global = ($rate->limiter('global') as nonnull)();
    invariant($global is dict<_, _>, 'Expected the original dictionary');
    $other = $global['three'] ?? null;
    invariant(
        ($global['one'] ?? null)?->key === 'attempts:4:decay:5' &&
            ($global['two'] ?? null)?->key === 'attempts:8:decay:120' &&
            $other?->key === 'separate' &&
            $other?->decaySeconds === 172800,
        'Global duplicates receive unprefixed keys and preserve named entries',
    );

    $keyed = Limit::perSecond(2)->by('0')
        ->after($response ==> $response->status === 500)
        ->response(
            ($_request, $headers) ==>
                new Response((string)($headers['Retry-After'] ?? 0), 429),
        );
    $rate->for('one', (mixed ...$_args) ==> $keyed);
    $single = ($rate->limiter('one') as nonnull)();
    invariant($single is Limit, 'Single limits pass through');
    $after = $single->afterCallback as nonnull;
    $response = $single->responseCallback as nonnull;
    invariant(
        $single->key === '0' &&
            $single->fallbackKey() === 'attempts:2:decay:1' &&
            $after(new Response('', 500)) &&
            $response(new Request('GET', '/'), dict['Retry-After' => 2])
                ->body ===
                '2',
        'Single limits retain their key and both configured callbacks',
    );
}

async function throttle_middleware_contract(
    \Illuminate\Cache\Repository $cache,
): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', 3000);
    $rate = new RateLimiter($cache, $clock);
    $throttle = new ThrottleRequests($rate);
    $rate->for(
        'responses',
        (mixed ...$_args) ==> vec[
            Limit::perMinute(5)->by('before'),
            Limit::perSecond(1, 30)->by('after')
                ->after($response ==> $response->status >= 400)
                ->response(
                    ($request, $headers) ==> new Response(
                        'blocked '.$request->path,
                        429,
                        \HH\Lib\Dict\map($headers, $value ==> (string)$value),
                    ),
                ),
        ],
    );
    $rate->for('direct', (mixed ...$_args) ==> new Response('direct', 418));
    $rate->for('unlimited', (mixed ...$_args) ==> Limit::none());
    $rate->for('outer', (mixed ...$_args) ==> Limit::perMinute(5));
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->named(
            Hacklar\Method::GET,
            'throttle.integer',
            '/int-limit',
            async $_request ==> new Response('ok', 200),
            vec[$throttle->with(1, 0.5, 'integer:')],
        );
        $router->named(
            Hacklar\Method::GET,
            'throttle.response',
            '/named-limit',
            async $request ==> new Response(
                (string)(
                    await $rate->attempts(
                        \hash('md5', 'responsesbefore') as string,
                    )
                ),
                ($request->query['fail'] ?? null) === true ? 422 : 200,
            ),
            vec[$throttle->using('responses')],
        );
        $router->named(
            Hacklar\Method::GET,
            'throttle.direct',
            '/direct-limit',
            async $_request ==> new Response('next', 200),
            vec[$throttle->using('direct')],
        );
        $router->named(
            Hacklar\Method::GET,
            'throttle.unlimited',
            '/unlimited-limit',
            async $_request ==> new Response('', 204),
            vec[$throttle->using('unlimited')],
        );
        $router->named(
            Hacklar\Method::GET,
            'throttle.outer',
            '/outer-limit',
            async $_request ==> new Response('', 200, dict[
                'x-ratelimit-limit' => '2',
                'x-ratelimit-remaining' => '0',
            ]),
            vec[$throttle->using('outer')],
        );
    })
        ->create();

    $integer = new Request('GET', '/int-limit');
    $integer->remoteAddress = '203.0.113.10';
    $allowed = await $app->handle($integer);
    $denied = await $app->handle($integer);
    $integer->remoteAddress = '203.0.113.11';
    $distinct = await $app->handle($integer);
    invariant(
        $allowed->status === 200 &&
            ($allowed->headers['X-RateLimit-Limit'] ?? null) === '1' &&
            ($allowed->headers['X-RateLimit-Remaining'] ?? null) === '0' &&
            $denied->status === 429 &&
            ($denied->headers['Retry-After'] ?? null) === '30' &&
            ($denied->headers['X-RateLimit-Reset'] ?? null) === '3030' &&
            $distinct->status === 200,
        'Integer limits identify anonymous clients and render a standard 429',
    );
    $integer->setRequestUser('known-principal', 'authenticated');
    $firstForUser = await $app->handle($integer);
    $integer->remoteAddress = '203.0.113.12';
    $sameUser = await $app->handle($integer);
    invariant(
        $firstForUser->status === 200 && $sameUser->status === 429,
        'Integer limits identify authenticated clients by principal across addresses',
    );

    $named = new Request('GET', '/named-limit');
    $success = await $app->handle($named);
    $afterSuccess =
        await $rate->attempts(\hash('md5', 'responsesafter') as string);
    $named->query['fail'] = true;
    $failure = await $app->handle($named);
    $denied = await $app->handle($named);
    $beforeDenied =
        await $rate->attempts(\hash('md5', 'responsesbefore') as string);
    invariant(
        $success->status === 200 &&
            $success->body === '1' &&
            $afterSuccess === 0 &&
            ($success->headers['X-RateLimit-Limit'] ?? null) === '1' &&
            ($success->headers['X-RateLimit-Remaining'] ?? null) === '1' &&
            $failure->status === 422 &&
            $failure->body === '2' &&
            ($failure->headers['X-RateLimit-Remaining'] ?? null) === '0' &&
            $denied->status === 429 &&
            $denied->body === 'blocked /named-limit' &&
            ($denied->headers['Retry-After'] ?? null) === '30' &&
            $beforeDenied === 2,
        'Stacked limits check all windows before hitting and count matching responses after handling',
    );

    $direct = await $app->handle(new Request('GET', '/direct-limit'));
    $unlimited = await $app->handle(new Request('GET', '/unlimited-limit'));
    $outer = await $app->handle(new Request('GET', '/outer-limit'));
    invariant(
        $direct->status === 418 &&
            $direct->body === 'direct' &&
            $unlimited->status === 204 &&
            !\HH\Lib\C\contains_key($unlimited->headers, 'X-RateLimit-Limit') &&
            ($outer->headers['x-ratelimit-limit'] ?? null) === '2' &&
            !\HH\Lib\C\contains_key($outer->headers, 'X-RateLimit-Limit'),
        'Direct and unlimited responses bypass throttling and tighter headers survive',
    );

    ThrottleRequests::shouldHashKeys(false);
    try {
        $asPlain = await $app->handle(new Request('GET', '/named-limit'));
        $plain = await $rate->attempts('responses:before');
        invariant(
            $asPlain->status === 200 && $plain === 1,
            'Use a plain named key',
        );
    } finally {
        ThrottleRequests::shouldHashKeys();
    }

    $missing = $throttle->using('absent');
    try {
        await $missing(
            new Request('GET', '/'),
            async $_request ==> new Response('', 200),
        );
        invariant_violation('An unknown limiter accepted the request');
    } catch (MissingRateLimiterException $error) {
        invariant(
            $error->getMessage() === 'Rate limiter [absent] is not defined.',
            'Unknown limiter error',
        );
    }
}

final class TimeProbe {
    use \Illuminate\Support\InteractsWithTime;

    public function __construct(private int $now) {}

    <<__Override>>
    protected function currentTime(): int {
        return $this->now;
    }

    public function until(\Illuminate\Support\TimeDelay $delay): int {
        return $this->secondsUntil($delay);
    }

    public function at(\Illuminate\Support\TimeDelay $delay): int {
        return $this->availableAt($delay);
    }

    public function atNow(): int {
        return $this->availableAt();
    }

    public function interval(
        \Illuminate\Support\TimeDelay $delay,
    ): \Illuminate\Support\TimeDelayEnd {
        return $this->parseDateInterval($delay);
    }

    public function humans(float $start, ?float $end = null): string {
        return $this->runTimeForHumans($start, $end);
    }
}

function interacts_with_time_contract(): void {
    $time = new TimeProbe(1000);
    $later = new \DateTimeImmutable('@1060');
    $earlier = new \DateTimeImmutable('@900');
    $parsed = $time->interval(new \DateInterval('PT30S'));
    invariant(
        $time->until(15) === 15 &&
            $time->until($later) === 60 &&
            $time->until($earlier) === 0 &&
            $time->until(new \DateInterval('PT2M')) === 120 &&
            $time->at(5) === 1005 &&
            $time->atNow() === 1000 &&
            $time->at($later) === 1060 &&
            $time->at(new \DateInterval('PT1M')) === 1060 &&
            $parsed is \DateTimeInterface &&
            $parsed->getTimestamp() === 1030 &&
            $time->interval(7) === 7,
        'Delays resolve to seconds and timestamps',
    );
    invariant(
        $time->humans(1.0, 1.25) === '250.00ms' &&
            $time->humans(0.0, 65.02) === '1m 5s 20ms' &&
            \HH\Lib\Str\ends_with($time->humans((float)\microtime(true)), 'ms'),
        'Run times read in short units',
    );
}

async function deferred_callbacks_contract(): Awaitable<void> {
    $ran = new \HH\Lib\Ref(vec[]);
    $record = (string $name) ==> async () ==> {
        $ran->value[] = $name;
    };
    $deferred = new \Illuminate\Support\Defer\DeferredCallbackCollection();
    $deferred->push($record('first'));
    $deferred->once('named', $record('named'));
    $deferred->once('named', $record('duplicate'));
    $deferred->offsetSet('extra', $record('extra'));
    $deferred->offsetSet(null, $record('appended'));
    $deferred->once('dropped', $record('dropped'));
    $deferred->forget('dropped');
    $deferred->once('unset', $record('unset'));
    $deferred->offsetUnset('unset');
    $counted = $deferred->count();
    $hasNamed = $deferred->offsetExists('named') &&
        $deferred->offsetGet('named') is nonnull &&
        $deferred->offsetGet('missing') is null &&
        $deferred->first() is nonnull;
    await $deferred->invokeWhen(($key, $_) ==> $key is string);
    $afterNamed = $ran->value;
    await $deferred->invoke();
    $deferred->push($record('late'));
    await $deferred->invoke();
    invariant(
        $counted === 4 &&
            $hasNamed &&
            $afterNamed === vec['named', 'extra'] &&
            $ran->value ===
                vec['named', 'extra', 'first', 'appended', 'late'] &&
            $deferred->count() === 0 &&
            $deferred->first() is null,
        'Deferred callbacks run once, by key, filtered or all',
    );
}

<<__EntryPoint>>
async function cache_test(): Awaitable<void> {
    interacts_with_time_contract();
    await deferred_callbacks_contract();
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $open = $mysql
        ? \App\connect()
        : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    $db = await $open;
    try {
        await $db->execute(
            Hacklar\Sql::raw('CREATE TEMPORARY TABLE cache (')
                ->then(Hacklar\Sql::identifier('key'))
                ->then(Hacklar\Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, value MEDIUMTEXT NOT NULL, expiration BIGINT NOT NULL)',
                )),
        );
        await $db->execute(
            Hacklar\Sql::raw('CREATE TEMPORARY TABLE cache_locks (')
                ->then(Hacklar\Sql::identifier('key'))
                ->then(Hacklar\Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, owner VARCHAR(255) NOT NULL, expiration BIGINT NOT NULL)',
                )),
        );
        $cache = new \Illuminate\Cache\Repository(
            new \Illuminate\Cache\DatabaseStore($db, 'cache'),
        );
        await cache_contract($cache);
        await cache_maintenance_contract($cache);
        await named_rate_limiter_contract($cache);
        await throttle_middleware_contract($cache);
        $services = new \Illuminate\Container\Container();
        $services->instance<\Illuminate\Database\Connection>($db);
        $manager = new \Illuminate\Cache\CacheManager($services, shape(
            'default' => 'failover',
            'stores' => dict[
                'broken' => shape(
                    'driver' => 'database',
                    'table' => 'missing_cache_table',
                ),
                'database' => shape(
                    'driver' => 'database',
                    'table' => 'cache',
                ),
                'failover' => shape(
                    'driver' => 'failover',
                    'stores' => vec['broken', 'database'],
                ),
            ],
        ));
        $fallback = $manager->store();
        $memo = $manager->memo();
        invariant((await $memo->get('memo')) is null, 'Initial memo miss');
        await $fallback->put('memo', 'one', 60);
        invariant((await $memo->get('memo')) is null, 'Miss memoized');
        await $memo->put('memo', 'two', 60);
        invariant(
            (await $memo->get('memo')) === 'two',
            'Write invalidates memo',
        );
        invariant(
            !(await $memo->add('memo', 'three', 60)),
            'Add on existing memo',
        );
        invariant((await $memo->pull('memo')) === 'two', 'Pull via fallback');
        invariant(
            (await $memo->increment('memo')) === false,
            'Missing database counters return false',
        );
        await $memo->add('memo', 0, 60);
        invariant(
            (await $memo->increment('memo', 2)) === 2,
            'Fallback counter',
        );
        await $memo->forget('memo');
        invariant((await $memo->get('memo')) is null, 'Forgot memoized value');
        foreach (
            vec<\Illuminate\Contracts\Cache\Store>[
                $memo->getStore(),
                new \Illuminate\Cache\DatabaseStore($db, 'cache'),
            ] as $store
        ) {
            $results = vec[
                await $store->putMany(dict['s1' => 1, 's2' => 'b'], 60),
                await $store->forever('s3', 'c'),
            ];
            $many = await $store->many(vec['s1', 's2', 's3', 's4']);
            $counter = await $store->decrement('s1', 1);
            $results[] = await $store->touch('s2', 30);
            $results[] = !await $store->touch('s4', 30);
            invariant(
                $results === vec[true, true, true, true] &&
                    $many ===
                        dict[
                            's1' => 1,
                            's2' => 'b',
                            's3' => 'c',
                            's4' => null,
                        ] &&
                    $counter === 0 &&
                    $store->getPrefix() === '',
                'Stores share the contract helpers',
            );
            await $store->forget('s1');
            await $store->forget('s2');
            await $store->forget('s3');
        }
        $memoStore = $memo->getStore();
        $driver = new \Illuminate\Cache\DatabaseStore($db, 'cache');
        await $memoStore->putMany(dict['m1' => 5], 60);
        await $driver->putMany(dict['d1' => 5], 60);
        $concrete = vec[];
        $concrete[] = await $memoStore->decrement('m1');
        $concrete[] = await $driver->decrement('d1');
        $concrete[] = await $memoStore->forever('m2', 'x');
        $concrete[] = await $driver->forever('d2', 'x');
        $concrete[] = await $memoStore->many(vec['m2']);
        $concrete[] = await $driver->many(vec['d2']);
        $concrete[] = await $memoStore->touch('m2', 30);
        $concrete[] = await $driver->touch('d2', 30);
        invariant(
            $concrete ===
                vec[
                    4,
                    4,
                    true,
                    true,
                    dict['m2' => 'x'],
                    dict['d2' => 'x'],
                    true,
                    true,
                ],
            'Concrete stores implement the helpers',
        );
        await $memo->put('flushed', 'kept', 60);
        $before = await $memo->get('flushed');
        $flushed = await $memo->flush();
        $after = await $memo->get('flushed');
        await $fallback->put('cleared', 'kept', 60);
        $cleared = await $fallback->clear();
        $gone = await $fallback->get('cleared');
        invariant(
            $before === 'kept' &&
                $flushed &&
                $after is null &&
                $cleared &&
                $gone is null,
            'Flushing empties the store and the memo',
        );
        $pending = new \Illuminate\Support\Defer\DeferredCallbackCollection();
        $loads = new \HH\Lib\Ref(0);
        $load = async () ==> {
            $loads->value++;
            return "test:\0".(string)$loads->value;
        };
        $flexible = () ==>
            $cache->flexible('report', tuple(0, 10), $load, null, $pending);
        invariant((await $flexible()) === "test:\0001", 'Cold read');
        await $flexible();
        await $flexible();
        invariant($loads->value === 1, 'Stale read defers refresh');
        await $pending->invoke();
        invariant($loads->value === 2, 'Single refresh for duplicate reads');
        $lock =
            new \Illuminate\Cache\DatabaseLock($db, 'cache_locks', 'held', 15);
        invariant(await $lock->acquire(), 'Lock acquired');
        $other = new \Illuminate\Cache\DatabaseLock(
            $db,
            'cache_locks',
            'held',
            15,
            'different',
        );
        invariant(
            await $other->get(async () ==> true) is null,
            'A held lock skips the callback',
        );
        invariant(!(await $other->refresh(90)), 'Foreign owner cannot renew');
        $restored = new \Illuminate\Cache\DatabaseLock(
            $db,
            'cache_locks',
            'held',
            15,
            $lock->owner(),
        );
        invariant(await $restored->refresh(), 'Owning worker renews');
        invariant(await $restored->release(), 'Owning worker releases');
        $held =
            new \Illuminate\Cache\DatabaseLock($db, 'cache_locks', 'owned', 15);
        invariant(await $held->acquire(), 'Lock acquired');
        $foreign = new \Illuminate\Cache\DatabaseLock(
            $db,
            'cache_locks',
            'owned',
            15,
            'someone',
        );
        $heldOwner = await $held->isOwnedBy($held->owner());
        $locked = await $foreign->isLocked();
        $mine = await $held->isOwnedByCurrentProcess();
        $theirs = await $foreign->isOwnedByCurrentProcess();
        await $foreign->forceRelease();
        $released = await $held->isOwnedBy(null);
        $stillLocked = await $held->isLocked();
        invariant(
            $heldOwner &&
                $locked &&
                $mine &&
                !$theirs &&
                $released &&
                !$stillLocked,
            'Lock owners can be inspected and locks force-released',
        );
        $ran = await $cache->withoutOverlapping('exclusive', async () ==> {
            $inner = new \Illuminate\Cache\DatabaseLock(
                $db,
                'cache_locks',
                'exclusive',
                5,
            );
            if (!await $inner->acquire()) $inner = null;
            return $inner is null ? 'guarded' : 'open';
        });
        $timed =
            await $cache->withoutOverlapping('timed', async () ==> 'ok', 30, 0);
        $free = new \Illuminate\Cache\DatabaseLock(
            $db,
            'cache_locks',
            'exclusive',
            5,
        );
        if (!await $free->acquire()) $free = null;
        await (
            new \Illuminate\Cache\DatabaseLock($db, 'cache_locks', 'stale', 60)
        )->acquire();
        $flushedLocks = await $cache->flushLocks();
        $reacquired =
            new \Illuminate\Cache\DatabaseLock($db, 'cache_locks', 'stale', 60);
        if (!await $reacquired->acquire()) $reacquired = null;
        invariant(
            $ran === 'guarded' &&
                $timed === 'ok' &&
                $free is nonnull &&
                $flushedLocks &&
                $reacquired is nonnull &&
                $cache->supportsFlushingLocks() &&
                !$cache->supportsTags(),
            'withoutOverlapping holds the lock for the callback; flushLocks clears locks',
        );
    } finally {
        await $db->close();
    }
}
