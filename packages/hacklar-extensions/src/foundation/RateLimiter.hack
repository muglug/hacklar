namespace Hacklar;

case type RateLimiterBackend = \Illuminate\Database\Connection | \Hacklar\Redis;

final class RateLimiter {
    public function __construct(
        private RateLimiterBackend $db,
        private ?\Hacklar\Clock $clock = null,
    ) {}

    public function check(
        string $key,
        vec<\Hacklar\RateQuota> $limits,
    ): Awaitable<\Hacklar\RateLimitResult> {
        return $this->evaluate($key, $limits, false);
    }

    public function consume(
        string $key,
        vec<\Hacklar\RateQuota> $limits,
    ): Awaitable<\Hacklar\RateLimitResult> {
        return $this->evaluate($key, $limits, true);
    }

    public async function clear(
        string $key,
        vec<\Hacklar\RateQuota> $limits,
    ): Awaitable<void> {
        $id = self::bucketId($key, \Hacklar\TokenBucketMath::specs($limits));
        $db = $this->db;
        if ($db is \Hacklar\Redis)
            await \Hacklar\RedisTokenBuckets::clear($db, $id);
        else await \Hacklar\SqlTokenBuckets::clear($db, $id);
    }

    public async function prune(): Awaitable<int> {
        $db = $this->db;
        if ($db is \Hacklar\Redis) return 0;
        return await \Hacklar\SqlTokenBuckets::prune(
            $db,
            $this->nowMicroseconds(),
        );
    }

    public function throttleBuckets(
        (function(\Illuminate\Http\Request): string) $key,
        vec<\Hacklar\RateQuota> $limits,
    ): \HackCompat\Middleware {
        return $this->throttled(
            $request ==> $this->consume($key($request), $limits),
        );
    }

    private function throttled(
        (function(
            \Illuminate\Http\Request,
        ): Awaitable<\Hacklar\RateLimitResult>) $limit,
    ): \HackCompat\Middleware {
        return async (
            \Illuminate\Http\Request $request,
            \HackCompat\Handler $next,
        ) ==> {
            $result = await $limit($request);
            $result->enforce('Too many requests');
            $response = await $next($request);
            $response->headers =
                \HH\Lib\Dict\merge($response->headers, $result->headers());
            return $response;
        };
    }

    private function nowMicroseconds(): int {
        return $this->clock?->microseconds() ??
            \Hacklar\Clock::systemMicroseconds();
    }

    private static function bucketId(
        string $key,
        vec<\Hacklar\TokenBucketSpec> $specs,
    ): string {
        return \hash(
            'sha256',
            (\hash('sha256', $key) as string).
            ':'.
            (\json_encode($specs) as string),
        ) as string;
    }

    private async function evaluate(
        string $key,
        vec<\Hacklar\RateQuota> $limits,
        bool $consume,
    ): Awaitable<\Hacklar\RateLimitResult> {
        $specs = \Hacklar\TokenBucketMath::specs($limits);
        $id = self::bucketId($key, $specs);
        $now = $this->nowMicroseconds();
        $db = $this->db;
        $decision = await (
            $db is \Hacklar\Redis
                ? \Hacklar\RedisTokenBuckets::evaluate(
                    $db,
                    $id,
                    $specs,
                    $now,
                    $consume,
                )
                : \Hacklar\SqlTokenBuckets::evaluate(
                    $db,
                    $id,
                    $specs,
                    $now,
                    $consume,
                )
        );
        $maximum = $decision['maximum'];
        $retry = $decision['retry_after'];
        $hits = $retry === 0 ? $maximum - $decision['remaining'] : $maximum + 1;
        return new \Hacklar\RateLimitResult($maximum, $hits, $retry);
    }

    public async function allow(
        string $key,
        int $maximum,
        int $seconds,
    ): Awaitable<bool> {
        return (await $this->hit($key, $maximum, $seconds))->allowed();
    }
    public function throttle(
        (function(\Illuminate\Http\Request): string) $key,
        int $maximum,
        int $seconds,
    ): \HackCompat\Middleware {
        return $this->throttled(
            $request ==> $this->hit($key($request), $maximum, $seconds),
        );
    }
    public async function hit(
        string $key,
        int $maximum,
        int $seconds,
    ): Awaitable<\Hacklar\RateLimitResult> {
        invariant($maximum > 0 && $seconds > 0, 'Invalid rate limit');
        $now = $this->clock?->timestamp() ?? \time();
        $id = \hash('sha256', $key) as string;
        $db = $this->db;
        if ($db is \Hacklar\Redis) {
            $cache = new \Illuminate\Cache\Repository(
                new \Illuminate\Cache\RedisStore(
                    new \Illuminate\Redis\RedisManager($db),
                    'cache:',
                ),
            );
            $counterKey = 'limit:'.$id;
            await $cache->add($counterKey.':timer', $now + $seconds, $seconds);
            await $cache->add($counterKey, 0, $seconds);
            $counter = await $cache->increment($counterKey);
            invariant($counter is int, 'Missing rate limit counter');
            $expiry = \Hacklar\Value::integer(
                await $cache->get($counterKey.':timer'),
            );
            return new \Hacklar\RateLimitResult(
                $maximum,
                $counter,
                \HH\Lib\Math\maxva(0, $expiry - $now),
            );
        }
        $hits = await $db->transaction(
            async $tx ==> {
                $sql = \Hacklar\Sql::raw(
                    'INSERT INTO lara_limits (id, window_start, hits) VALUES ',
                )
                    ->then(
                        \Hacklar\Sql::join(
                            vec[
                                \Hacklar\Sql::value($id),
                                \Hacklar\Sql::value($now),
                                \Hacklar\Sql::value(1),
                            ],
                            \Hacklar\Sql::raw(', '),
                        )->parens(),
                    )
                    ->then(
                        $tx->dialect() === \Hacklar\Dialect::MYSQL
                            ? \Hacklar\Sql::raw(
                                ' ON DUPLICATE KEY UPDATE hits = CASE WHEN ',
                            )
                            : \Hacklar\Sql::raw(
                                ' ON CONFLICT(id) DO UPDATE SET hits = CASE WHEN ',
                            ),
                    )
                    ->then(\Hacklar\Sql::raw('window_start + '))
                    ->then(\Hacklar\Sql::value($seconds))
                    ->then(\Hacklar\Sql::raw(' <= '))
                    ->then(\Hacklar\Sql::value($now))
                    ->then(\Hacklar\Sql::raw(
                        ' THEN 1 ELSE hits + 1 END, window_start = CASE WHEN window_start + ',
                    ))
                    ->then(\Hacklar\Sql::value($seconds))
                    ->then(\Hacklar\Sql::raw(' <= '))
                    ->then(\Hacklar\Sql::value($now))
                    ->then(\Hacklar\Sql::raw(' THEN '))
                    ->then(\Hacklar\Sql::value($now))
                    ->then(\Hacklar\Sql::raw(' ELSE window_start END'));
                await $tx->execute($sql);
                $result = await $tx->execute(
                    \Hacklar\Sql::raw(
                        'SELECT hits, window_start FROM lara_limits WHERE id = ',
                    )->then(\Hacklar\Sql::value($id)),
                );
                return tuple(
                    \Hacklar\Value::integer($result['rows'][0]['hits'] ?? null),
                    \Hacklar\Value::integer(
                        $result['rows'][0]['window_start'] ?? null,
                    ),
                );
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
        list($count, $start) = $hits;
        return new \Hacklar\RateLimitResult(
            $maximum,
            $count,
            \HH\Lib\Math\maxva(0, $start + $seconds - $now),
        );
    }
}
