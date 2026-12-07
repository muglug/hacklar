namespace Hacklar\Test;

use namespace HH\Lib\{C, File, SecureRandom, Vec};
use namespace Hacklar;

<<__EntryPoint>>
async function rate_bucket_tests(): Awaitable<void> {
    $prefix = 'buckets-'.SecureRandom\string(16, '0123456789abcdef');
    $clock = new Hacklar\Clock('UTC', 1000);
    if (\App\setting('TEST_RATE_BUCKETS_REDIS', '') === '1') {
        $first = new \Hacklar\RateLimiter(\App\redis($prefix.':'), $clock);
        $second = new \Hacklar\RateLimiter(\App\redis($prefix.':'), $clock);
        await rate_bucket_contract($first, $second, $clock, $prefix);
        echo "Redis token buckets passed\n";
        return;
    }

    using $file = File\temporary_file('larahack-rate-bucket-');
    $path = $file->getHandle()->getPath();
    $db = await \App\connect(null, $path);
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        $peer = await \App\connect(null, $path);
        try {
            $first = new \Hacklar\RateLimiter($db, $clock);
            $second = new \Hacklar\RateLimiter($peer, $clock);
            $quotas = vec[shape('maximum' => 1, 'seconds' => 3)];
            $count = Hacklar\Sql::raw(
                'SELECT count(*) AS count FROM lara_token_buckets',
            );
            $before = await $db->execute($count);
            $result = await $first->check($prefix.':readonly', $quotas);
            invariant($result->allowed(), 'A new bucket has its full capacity');
            $after = await $db->execute($count);
            invariant(
                $after['rows'] === $before['rows'],
                'Checking a new group does not create a row',
            );
            await rate_bucket_contract($first, $second, $clock, $prefix);
            await $first->consume($prefix.':expired', $quotas);
            $clock->advance(30);
            invariant(
                await $first->prune() >= 1,
                'Prune removes expired SQL buckets',
            );
            $after = await $first->check($prefix.':expired', $quotas);
            invariant(
                $after->allowed() && $after->hits === 0,
                'Expired quota reads as full',
            );
        } finally {
            await $peer->close();
        }
        echo ($db->dialect() === Hacklar\Dialect::MYSQL ? 'MySQL' : 'SQLite').
            " token buckets passed\n";
    } finally {
        await $db->close();
    }
}

async function rate_bucket_contract(
    \Hacklar\RateLimiter $first,
    \Hacklar\RateLimiter $second,
    Hacklar\Clock $clock,
    string $prefix,
): Awaitable<void> {
    $fast = shape('maximum' => 1, 'seconds' => 2);
    $slow = shape('maximum' => 1, 'seconds' => 3);
    $limits = vec[$fast, $slow];
    $key = $prefix.':stacked';
    for ($i = 0; $i < 2; $i++) {
        $checked = await $first->check($key, $limits);
        invariant(
            $checked->allowed() && $checked->hits === 0,
            'Checks never consume credit',
        );
    }
    $firstHit = await $first->consume($key, $limits);
    invariant(
        $firstHit->allowed() &&
            ($firstHit->headers()['X-RateLimit-Remaining'] ?? null) === '0',
        'The first hit spends both quotas',
    );
    $clock->advance(2);
    $blocked = await $second->consume($key, vec[$slow, $fast, $slow]);
    invariant(
        !$blocked->allowed() && $blocked->retryAfter === 1,
        'Quota order and duplicate entries preserve the atomic group',
    );
    $clock->advance(1);
    $secondHit = await $first->consume($key, $limits);
    invariant(
        $secondHit->allowed(),
        'A blocked slower quota did not debit the fast quota',
    );
    $clock->advance(-2);
    $past = await $second->check($key, $limits);
    invariant(
        !$past->allowed() && $past->retryAfter === 5,
        'A backward clock movement does not replenish the group',
    );
    $clock->advance(5);
    $nextHit = await $first->consume($key, $limits);
    invariant($nextHit->allowed(), 'The clock can catch up to the next token');
    await $second->clear($key, vec[$slow, $fast]);
    $fresh = await $first->check($key, $limits);
    invariant(
        $fresh->allowed() && $fresh->hits === 0,
        'Clear removes the whole quota group',
    );

    $competing = $prefix.':parallel';
    $budget = vec[shape('maximum' => 3, 'seconds' => 30)];
    $attempts = vec[];
    for ($i = 0; $i < 12; $i++) {
        $limiter = $i % 2 === 0 ? $first : $second;
        $attempts[] = $limiter->consume($competing, $budget);
    }
    $results = await Vec\from_async($attempts);
    invariant(
        C\count(Vec\filter($results, $result ==> $result->allowed())) === 3,
        'Concurrent callers share a single budget',
    );
    $clock->advance(10);
    $refilled = await $first->consume($competing, $budget);
    invariant(
        $refilled->allowed() && $refilled->hits === 3,
        'A depleted bucket refills one request before the full window',
    );
    await $first->clear($competing, $budget);

    $guard =
        $first->throttleBuckets($request ==> $prefix.$request->path, $limits);
    $request = new \Illuminate\Http\Request('GET', '/limited');
    $respond = async (\Illuminate\Http\Request $_request) ==>
        new \Illuminate\Http\Response('', 204);
    $response = await $guard($request, $respond);
    invariant(
        $response->status === 204 &&
            ($response->headers['X-RateLimit-Remaining'] ?? null) === '0',
        'Bucket middleware includes quota headers',
    );
    try {
        await $guard($request, $respond);
        invariant_violation('Bucket middleware accepted an exhausted request');
    } catch (Hacklar\HttpError $blockedError) {
        invariant(
            $blockedError->status === 429 &&
                ($blockedError->headers['Retry-After'] ?? null) === '3',
            'Bucket middleware sends Retry-After',
        );
    }
    await $second->clear($prefix.$request->path, $limits);
}
