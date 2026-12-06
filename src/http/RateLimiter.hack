namespace Lara;

type RateQuota = shape('maximum' => int, 'seconds' => int);

// Increment under a unique key before reading the counter on the same transaction.
final class RateLimitResult {
  public function __construct(
    public int $maximum,
    public int $hits,
    public int $retryAfter,
  ) {}
  public function allowed(): bool {
    return $this->hits <= $this->maximum;
  }
  public function headers(): dict<string, string> {
    $headers = dict[
      'X-RateLimit-Limit' => (string)$this->maximum,
      'X-RateLimit-Remaining' =>
        (string)\HH\Lib\Math\maxva(0, $this->maximum - $this->hits),
    ];
    if (!$this->allowed()) $headers['Retry-After'] = (string)$this->retryAfter;
    return $headers;
  }
  public function enforce(string $message): void {
    if (!$this->allowed()) throw new HttpError(429, $message, $this->headers());
  }
}

final class RateLimiter {
  public function __construct(
    private LockBackend $db,
    private ?Clock $clock = null,
  ) {}

  public function check(
    string $key,
    vec<RateQuota> $limits,
  ): Awaitable<RateLimitResult> {
    return $this->evaluate($key, $limits, false);
  }

  public function consume(
    string $key,
    vec<RateQuota> $limits,
  ): Awaitable<RateLimitResult> {
    return $this->evaluate($key, $limits, true);
  }

  public async function clear(
    string $key,
    vec<RateQuota> $limits,
  ): Awaitable<void> {
    $id = self::bucketId($key, TokenBucketMath::specs($limits));
    $db = $this->db;
    if ($db is Redis) await RedisTokenBuckets::clear($db, $id);
    else await SqlTokenBuckets::clear($db, $id);
  }

  public async function prune(): Awaitable<int> {
    $db = $this->db;
    if ($db is Redis) return 0;
    return await SqlTokenBuckets::prune($db, $this->nowMicroseconds());
  }

  public function throttleBuckets(
    (function(Request): string) $key,
    vec<RateQuota> $limits,
  ): Middleware {
    return
      $this->throttled($request ==> $this->consume($key($request), $limits));
  }

  private function throttled(
    (function(Request): Awaitable<RateLimitResult>) $limit,
  ): Middleware {
    return async (Request $request, Handler $next) ==> {
      $result = await $limit($request);
      $result->enforce('Too many requests');
      $response = await $next($request);
      $response->headers =
        \HH\Lib\Dict\merge($response->headers, $result->headers());
      return $response;
    };
  }

  private function nowMicroseconds(): int {
    return $this->clock?->microseconds() ?? Clock::systemMicroseconds();
  }

  private static function bucketId(
    string $key,
    vec<TokenBucketSpec> $specs,
  ): string {
    return \hash(
      'sha256',
      (\hash('sha256', $key) as string).':'.(\json_encode($specs) as string),
    ) as string;
  }

  private async function evaluate(
    string $key,
    vec<RateQuota> $limits,
    bool $consume,
  ): Awaitable<RateLimitResult> {
    $specs = TokenBucketMath::specs($limits);
    $id = self::bucketId($key, $specs);
    $now = $this->nowMicroseconds();
    $db = $this->db;
    $decision = await (
      $db is Redis
        ? RedisTokenBuckets::evaluate($db, $id, $specs, $now, $consume)
        : SqlTokenBuckets::evaluate($db, $id, $specs, $now, $consume)
    );
    $maximum = $decision['maximum'];
    $retry = $decision['retry_after'];
    $hits = $retry === 0 ? $maximum - $decision['remaining'] : $maximum + 1;
    return new RateLimitResult($maximum, $hits, $retry);
  }

  public async function allow(
    string $key,
    int $maximum,
    int $seconds,
  ): Awaitable<bool> {
    return (await $this->hit($key, $maximum, $seconds))->allowed();
  }
  public function throttle(
    (function(Request): string) $key,
    int $maximum,
    int $seconds,
  ): Middleware {
    return $this->throttled(
      $request ==> $this->hit($key($request), $maximum, $seconds),
    );
  }
  public async function hit(
    string $key,
    int $maximum,
    int $seconds,
  ): Awaitable<RateLimitResult> {
    invariant($maximum > 0 && $seconds > 0, 'Invalid rate limit');
    $now = $this->clock?->timestamp() ?? \time();
    $start = $now - $now % $seconds;
    $id = \hash('sha256', $key) as string;
    $retry = $start + $seconds - $now;
    $db = $this->db;
    if ($db is Redis) {
      $counter = await (new Cache($db))->increment(
        'limit:'.$id.':'.(string)$start,
        1,
        $retry,
      );
      return new RateLimitResult($maximum, $counter, $retry);
    }
    $hits = await $db->transaction(
      async $tx ==> {
        $sql = Sql::raw(
          'INSERT INTO lara_limits (id, window_start, hits) VALUES ',
        )
          ->then(
            Sql::join(
              vec[Sql::value($id), Sql::value($start), Sql::value(1)],
              Sql::raw(', '),
            )->parens(),
          )
          ->then(
            $tx->dialect() === Dialect::MYSQL
              ? Sql::raw(
                  ' ON DUPLICATE KEY UPDATE hits = IF(window_start = VALUES(window_start), hits + 1, 1), window_start = VALUES(window_start)',
                )
              : Sql::raw(
                  ' ON CONFLICT(id) DO UPDATE SET hits = CASE WHEN window_start = excluded.window_start THEN hits + 1 ELSE 1 END, window_start = excluded.window_start',
                ),
          );
        await $tx->execute($sql);
        $result = await $tx->execute(
          Sql::raw('SELECT hits FROM lara_limits WHERE id = ')->then(
            Sql::value($id),
          ),
        );
        return Value::integer($result['rows'][0]['hits'] ?? null);
      },
      $db->dialect() === Dialect::SQLITE,
    );
    return new RateLimitResult($maximum, $hits, $retry);
  }
}
