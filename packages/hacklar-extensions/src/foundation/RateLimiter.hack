namespace Lara;
final class RateLimiter {
    public function __construct(
        private \Lara\LockBackend $db,
        private ?\Lara\Clock $clock = null,
    ) {}

    public function check(
        string $key,
        vec<\Lara\RateQuota> $limits,
    ): Awaitable<\Lara\RateLimitResult> {
        return $this->evaluate($key, $limits, false);
    }

    public function consume(
        string $key,
        vec<\Lara\RateQuota> $limits,
    ): Awaitable<\Lara\RateLimitResult> {
        return $this->evaluate($key, $limits, true);
    }

    public async function clear(
        string $key,
        vec<\Lara\RateQuota> $limits,
    ): Awaitable<void> {
        $id = self::bucketId($key, \Lara\TokenBucketMath::specs($limits));
        $db = $this->db;
        if ($db is \Lara\Redis) await \Lara\RedisTokenBuckets::clear($db, $id);
        else await \Lara\SqlTokenBuckets::clear($db, $id);
    }

    public async function prune(): Awaitable<int> {
        $db = $this->db;
        if ($db is \Lara\Redis) return 0;
        return
            await \Lara\SqlTokenBuckets::prune($db, $this->nowMicroseconds());
    }

    public function throttleBuckets(
        (function(\Illuminate\Http\Request): string) $key,
        vec<\Lara\RateQuota> $limits,
    ): \Lara\Middleware {
        return $this->throttled(
            $request ==> $this->consume($key($request), $limits),
        );
    }

    private function throttled(
        (function(
            \Illuminate\Http\Request,
        ): Awaitable<\Lara\RateLimitResult>) $limit,
    ): \Lara\Middleware {
        return async (
            \Illuminate\Http\Request $request,
            \Lara\Handler $next,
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
        return
            $this->clock?->microseconds() ?? \Lara\Clock::systemMicroseconds();
    }

    private static function bucketId(
        string $key,
        vec<\Lara\TokenBucketSpec> $specs,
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
        vec<\Lara\RateQuota> $limits,
        bool $consume,
    ): Awaitable<\Lara\RateLimitResult> {
        $specs = \Lara\TokenBucketMath::specs($limits);
        $id = self::bucketId($key, $specs);
        $now = $this->nowMicroseconds();
        $db = $this->db;
        $decision = await (
            $db is \Lara\Redis
                ? \Lara\RedisTokenBuckets::evaluate(
                    $db,
                    $id,
                    $specs,
                    $now,
                    $consume,
                )
                : \Lara\SqlTokenBuckets::evaluate(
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
        return new \Lara\RateLimitResult($maximum, $hits, $retry);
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
    ): \Lara\Middleware {
        return $this->throttled(
            $request ==> $this->hit($key($request), $maximum, $seconds),
        );
    }
    public async function hit(
        string $key,
        int $maximum,
        int $seconds,
    ): Awaitable<\Lara\RateLimitResult> {
        invariant($maximum > 0 && $seconds > 0, 'Invalid rate limit');
        $now = $this->clock?->timestamp() ?? \time();
        $id = \hash('sha256', $key) as string;
        $db = $this->db;
        if ($db is \Lara\Redis) {
            $cache = new \Illuminate\Cache\Repository($db);
            $counterKey = 'limit:'.$id;
            await $cache->add($counterKey.':timer', $now + $seconds, $seconds);
            await $cache->add($counterKey, 0, $seconds);
            $counter = await $cache->increment($counterKey);
            invariant($counter is int, 'Missing rate limit counter');
            $expiry =
                \Lara\Value::integer(await $cache->get($counterKey.':timer'));
            return new \Lara\RateLimitResult(
                $maximum,
                $counter,
                \HH\Lib\Math\maxva(0, $expiry - $now),
            );
        }
        $hits = await $db->transaction(
            async $tx ==> {
                $sql = \Lara\Sql::raw(
                    'INSERT INTO lara_limits (id, window_start, hits) VALUES ',
                )
                    ->then(
                        \Lara\Sql::join(
                            vec[
                                \Lara\Sql::value($id),
                                \Lara\Sql::value($now),
                                \Lara\Sql::value(1),
                            ],
                            \Lara\Sql::raw(', '),
                        )->parens(),
                    )
                    ->then(
                        $tx->dialect() === \Lara\Dialect::MYSQL
                            ? \Lara\Sql::raw(
                                ' ON DUPLICATE KEY UPDATE hits = CASE WHEN ',
                            )
                            : \Lara\Sql::raw(
                                ' ON CONFLICT(id) DO UPDATE SET hits = CASE WHEN ',
                            ),
                    )
                    ->then(\Lara\Sql::raw('window_start + '))
                    ->then(\Lara\Sql::value($seconds))
                    ->then(\Lara\Sql::raw(' <= '))
                    ->then(\Lara\Sql::value($now))
                    ->then(\Lara\Sql::raw(
                        ' THEN 1 ELSE hits + 1 END, window_start = CASE WHEN window_start + ',
                    ))
                    ->then(\Lara\Sql::value($seconds))
                    ->then(\Lara\Sql::raw(' <= '))
                    ->then(\Lara\Sql::value($now))
                    ->then(\Lara\Sql::raw(' THEN '))
                    ->then(\Lara\Sql::value($now))
                    ->then(\Lara\Sql::raw(' ELSE window_start END'));
                await $tx->execute($sql);
                $result = await $tx->execute(
                    \Lara\Sql::raw(
                        'SELECT hits, window_start FROM lara_limits WHERE id = ',
                    )->then(\Lara\Sql::value($id)),
                );
                return tuple(
                    \Lara\Value::integer($result['rows'][0]['hits'] ?? null),
                    \Lara\Value::integer(
                        $result['rows'][0]['window_start'] ?? null,
                    ),
                );
            },
            1,
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
        list($count, $start) = $hits;
        return new \Lara\RateLimitResult(
            $maximum,
            $count,
            \HH\Lib\Math\maxva(0, $start + $seconds - $now),
        );
    }
}
