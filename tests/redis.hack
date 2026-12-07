namespace Hacklar\Test;

use namespace Hacklar;

<<__EntryPoint>>
async function redis_tests(): Awaitable<void> {
    $key = \HH\Lib\SecureRandom\string(20, '0123456789abcdef');
    $redis =
        \App\redis(\App\setting('REDIS_PREFIX', 'larahack:').'tests:'.$key.':');
    await redis_subscriptions($redis, $key);
    $cluster = \App\setting('TEST_REDIS_CLUSTER', '');
    if ($cluster !== '') await redis_cluster($cluster, $key);
    $connections = new \Illuminate\Redis\RedisManager($redis);
    $named = \App\redis('reports:'.$key.':', 'cache');
    $connections->add('reports', $named);
    invariant(
        $connections->connection()->key('cache', 'report') !==
            $connections->connection('reports')->key('cache', 'report'),
        'Named connection selects its configured prefix',
    );
    $report = $connections->connection('reports')->key('cache', 'report');
    await $connections->connection('reports')
        ->command(vec['SET', $report, 'ready', 'EX', '60']);
    invariant(
        await $connections->connection('reports')
            ->command(vec['GET', $report]) ===
            'ready',
        'Named connection command',
    );
    $connections->add('reports', $redis);
    invariant(
        $connections->connection('reports')->key('cache', 'report') !== $report,
        'Runtime redis replacement',
    );
    $connections->remove('reports');
    await $named->command(vec['DEL', $report]);
    $url = \App\setting('TEST_REDIS_URL', '');
    if ($url !== '') {
        $configured = Hacklar\Redis::fromUrl($url, 0, 'fixture:');
        invariant(
            await $configured->command(vec['PING']) === 'PONG' &&
                $configured->key('cache', 'x') === 'fixture:cache:x',
            'URL-based authenticated Redis connection',
        );
        $separator = \HH\Lib\Str\contains($url, '?') ? '&' : '?';
        $label = 'subscription-'.$key;
        $sub = Hacklar\Redis::fromUrl(
            $url.$separator.'client_name='.$label,
            0,
            'fixture:',
        );
        await redis_subscription_reconnect($configured, $sub, $label);
    }
    $batchKey = $redis->key('pipeline', $key);
    $batch = vec[
        vec['SET', $batchKey, '1'],
        vec['INCR', $batchKey],
        vec['MGET', $batchKey, $batchKey.'-missing'],
    ];
    invariant(
        await $redis->pipeline($batch) === vec['OK', 2, vec['2', null]],
        'Redis pipelined nested replies',
    );
    invariant(
        await $redis->pipeline($batch, true) === vec['OK', 2, vec['2', null]],
        'Redis MULTI/EXEC',
    );
    invariant(
        await $redis->request(vec['MGET', $batchKey]) === vec['2'],
        'Redis array response',
    );
    await $redis->command(vec['DEL', $batchKey]);
    $cache = new \Illuminate\Cache\Repository(
        new \Illuminate\Cache\RedisStore($connections, 'cache:'),
    );
    await cache_contract($cache);
    await cache_maintenance_contract($cache);
    $clock = new Hacklar\Clock('UTC', 120);
    $quota = new \Hacklar\RateLimiter($redis, $clock);
    invariant(await $quota->allow('limited', 1, 1), 'First Redis quota slot');
    invariant(!(await $quota->allow('limited', 1, 1)), 'Redis quota exhausted');
    await \HH\Asio\usleep(1100000);
    $clock->advance(1);
    invariant(await $quota->allow('limited', 1, 1), 'New Redis quota window');
    $connections->add('session-fixture', $redis);
    $services = new \Illuminate\Container\Container();
    $services->instance<\Illuminate\Redis\RedisManager>($connections);
    $manager = new \Illuminate\Session\SessionManager(
        $services,
        'redis',
        null,
        shape('redis_connection' => 'session-fixture'),
    );
    $sessions = $manager->driver()
        as \Illuminate\Session\CacheBasedSessionHandler;
    $sessionStore = $sessions->getCache()->getStore();
    invariant(
        $sessionStore is \Illuminate\Cache\RedisStore &&
            $sessionStore->connection() === $redis,
        'The session driver resolves the named Redis connection',
    );
    await sessions_contract($sessions);
    await session_blocking_contract($cache, $sessions);
    $bytes = "\x00\xffpayload\r\n";
    await $cache->put($key, $bytes, 1);
    invariant(await $cache->get($key) === $bytes, 'Binary-safe cache');
    // Laravel's Redis locks share the store's key space, so the lock takes
    // its own name.
    $lock = $cache->lock('lock:'.$key, 1);
    if (!await $lock->acquire()) $lock = null;
    invariant($lock is nonnull, 'A lock beside a cache item');
    invariant(
        !await $cache->lock('lock:'.$key, 30)->acquire(),
        'Locks contend',
    );
    await \HH\Asio\usleep(1100000);
    invariant(await $cache->get($key) is null, 'Redis TTL');
    $new = $cache->lock('lock:'.$key, 30);
    if (!await $new->acquire()) $new = null;
    invariant($new is nonnull, 'Expired lock can be reacquired');
    invariant(!await $lock->release(), 'Stale owner cannot unlock successor');
    invariant(await $new->release(), 'Owner releases');
    await $cache->put($key, '', 60);
    invariant(await $cache->get($key) === '', 'Empty string cache hit');
    await $cache->forget($key);
    invariant(await $cache->get($key) is null, 'Forget');
    $lane = new \Illuminate\Queue\RedisQueue($redis, 'high');
    await $lane->publish($key, 'high', 'priority', 0);
    $transport = new \Illuminate\Queue\RedisQueue($redis);
    invariant(
        await $transport->claim() is null,
        'Named queues do not consume each other',
    );
    invariant((await $lane->status())['ready'] === 1, 'Ready gauge');
    $priority = await $lane->claim();
    invariant((await $lane->status())['reserved'] === 1, 'Reserved gauge');
    invariant(
        $priority is nonnull && $priority['payload'] === 'priority',
        'Named Redis queue delivers its payload',
    );
    await $lane->finish($priority, null);
    await $lane->publish($key.'-running', 'high', 'running', 0);
    $running = await $lane->claim();
    invariant($running is nonnull, 'A worker has a reservation');
    await $lane->publish($key.'-scheduled', 'high', 'scheduled', \time() + 120);
    invariant(
        await $lane->clear() === 1,
        'Clear removes queued jobs and keeps the reservation',
    );
    invariant(
        (await $lane->status())['reserved'] === 1,
        'Reservation survived clearing',
    );
    await $lane->finish($running, null);
    await $lane->publishMany(vec[
        shape('id' => $key.'-a', 'name' => 'high', 'payload' => 'a', 'at' => 0),
        shape('id' => $key.'-b', 'name' => 'high', 'payload' => 'b', 'at' => 0),
    ]);
    invariant(
        (await $lane->status())['ready'] === 2,
        'Redis batch adds two jobs',
    );
    foreach (vec['a', 'b'] as $value) {
        $claimed = await $lane->claim();
        invariant(
            $claimed is nonnull && $claimed['payload'] === $value,
            'Redis batch delivery',
        );
        await $lane->finish($claimed, null);
    }

    await $transport->publish($key, 'test', $bytes, 0);
    $first = await $transport->claim();
    invariant(
        $first is nonnull && $first['payload'] === $bytes,
        'Redis queue preserves payload bytes',
    );
    invariant(
        await $transport->claim() is null,
        'An active lease excludes other workers',
    );
    await $redis->command(
        vec['ZADD', $redis->key('{jobs}', 'ready'), '0', $key],
    );
    $second = await $transport->claim();
    invariant($second is nonnull, 'Expired lease redelivered');
    await $transport->finish($first, null);
    await $redis->command(
        vec['ZADD', $redis->key('{jobs}', 'ready'), '0', $key],
    );
    $third = await $transport->claim();
    invariant($third is nonnull, 'Stale owner cannot acknowledge successor');
    invariant(
        await $transport->failed() === vec[],
        'Third attempt still leased',
    );
    await $transport->reject($third);
    invariant(
        await $transport->forgetFailed('other', \time()) === 0,
        'Remove only the selected failed job',
    );
    $failed = await $transport->failed();
    invariant(($failed[0]['attempts'] ?? null) === 3, 'Three attempts');
    invariant(await $transport->retry($key), 'Retry exhausted job');
    $retried = await $transport->claim();
    invariant($retried is nonnull, 'Retried job delivered');
    await $transport->finish($retried, \time() + 300);
    invariant(
        await $transport->claim() is null,
        'Workflow suspension delays delivery',
    );
    await $redis->command(
        vec['ZADD', $redis->key('{jobs}', 'ready'), '0', $key],
    );
    $resumed = await $transport->claim();
    invariant($resumed is nonnull, 'Resumed job');
    await $transport->finish($resumed, null);

    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        await redis_outbox_connections(
            $db,
            $redis,
            $named,
            \App\redis('imports:'.$key.':'),
        );
        $jobs = new Hacklar\JobQueue($db, $transport);
        await retry_delivery_contract($db, $jobs);
        await retry_policy_transport_contract($jobs);
        $received = new \HH\Lib\Ref<vec<string>>(vec[]);
        $jobs->register('echo', async $msg ==> {
            $received->value[] = $msg;
        });
        await $jobs->push('echo', 'direct');
        invariant(await $jobs->workOne(), 'Process directly dispatched job');
        try {
            await $db->transaction(async $tx ==> {
                await $jobs->enqueue($tx, 'echo', 'rollback', 0);
                throw new \RuntimeException('rollback');
            });
        } catch (\RuntimeException $_) {
        }
        invariant(!await $jobs->workOne(), 'Rolled-back job never dispatched');
        await $db->transaction(
            $tx ==> $jobs->enqueue($tx, 'echo', 'committed', 0),
        );
        invariant(await $jobs->workOne(), 'Process committed outbox job');
        invariant(
            $received->value === vec['direct', 'committed'],
            'Redis worker receipt',
        );
        await durable_group_failure_contract($jobs);
        await durable_batch_retry_contract($jobs);
        await durable_group_member_policy_contract($jobs);
        await typed_job_missing_provider_contract($db, $jobs);
        await wake_delivery_contract($db, $jobs);
        $jobs->register('captured.echo', async $_ ==> {
            throw new \RuntimeException('Fake job reached Redis worker');
        });
        $fake = new \Illuminate\Support\Testing\Fakes\QueueFake(
            $jobs,
            keyset['captured.echo'],
        );
        $payload = "\x00\xffredis";
        $batch_ids = await $jobs->pushMany(vec[
            shape(
                'name' => 'captured.echo',
                'payload' => $payload,
                'delay' => 33,
            ),
            shape('name' => 'echo', 'payload' => 'live Redis bulk'),
            shape('name' => 'captured.echo', 'payload' => 'second fake'),
        ]);
        $recorded = $fake->jobs();
        invariant(
            ($recorded[0]['id'] ?? null) === $batch_ids[0] &&
                ($recorded[0]['payload'] ?? null) === $payload &&
                ($recorded[0]['delay'] ?? null) === 33 &&
                ($recorded[1]['id'] ?? null) === $batch_ids[2],
            'Redis direct bulk filters captures and retains order, bytes, and delay',
        );
        invariant(await $jobs->workOne(), 'Only live entry reaches transport');
        invariant(
            !await $jobs->workOne() &&
                $received->value ===
                    vec['direct', 'committed', 'live Redis bulk'],
            'Live Redis job receives its original payload',
        );
    } finally {
        await $db->close();
    }
    echo "Redis cache, locks and queue integration passed\n";
}

async function redis_outbox_connections(
    \Illuminate\Database\Connection $db,
    Hacklar\Redis $redis,
    Hacklar\Redis $reportsRedis,
    Hacklar\Redis $importsRedis,
): Awaitable<void> {
    $connections = new \Hacklar\QueueConnections('redis', 'high');
    $connections->add(
        'redis',
        ($_db, $lane, $_short) ==>
            new \Illuminate\Queue\RedisQueue($redis, $lane),
    );
    $connections->add(
        'reports',
        ($_db, $lane, $_short) ==>
            new \Illuminate\Queue\RedisQueue($reportsRedis, $lane),
        'high',
    );
    $connections->add(
        'imports',
        ($_db, $lane, $_short) ==>
            new \Illuminate\Queue\RedisQueue($importsRedis, $lane),
        'high',
    );
    $connections->add(
        'reports-alias',
        ($_db, $lane, $_short) ==>
            new \Illuminate\Queue\RedisQueue($reportsRedis, $lane),
        'high',
    );
    $legacy = $connections->open($db);
    $reports = $connections->open($db, 'reports');
    $reportsLow = $connections->open($db, 'reports', 'low');
    $imports = $connections->open($db, 'imports');
    $received = new \HH\Lib\Ref<vec<string>>(vec[]);
    foreach (
        dict[
            'legacy' => $legacy,
            'reports' => $reports,
            'reports-low' => $reportsLow,
            'imports' => $imports,
        ] as $label => $queue
    ) {
        $queue->register('scoped.echo', async $message ==> {
            $received->value[] = $label.':'.$message;
        });
    }

    // This is the persisted representation that existed before named isolation.
    await Hacklar\Writes::insert($db, 'lara_queue_outbox', vec[dict[
        'id' => \HH\Lib\SecureRandom\string(48, '0123456789abcdef'),
        'queue_name' => 'high',
        'name' => 'scoped.echo',
        'payload' => 'old',
        'available' => 0,
        'attempts' => 0,
    ]]);
    invariant(!await $reports->workOne(), 'Named Redis ignores legacy rows');
    await $db->transaction(async $tx ==> {
        await $reports->enqueue($tx, 'scoped.echo', 'report', 0);
        await $reports->enqueue($tx, 'scoped.echo', 'clear me', \time() + 120);
        await $imports->enqueue($tx, 'scoped.echo', 'import', 0);
        await $reportsLow->enqueue($tx, 'scoped.echo', 'low', 0);
    });

    foreach (vec[$legacy, $reports, $reportsLow, $imports] as $queue)
        invariant(
            (await $queue->status())['ready'] === 1,
            'Every connection counts only its own staged jobs on the same lane',
        );
    invariant(
        (await $reports->status())['delayed'] === 1,
        'Named Redis counts its delayed staged job',
    );
    invariant(
        await $reports->workOne(),
        'Named Redis relays its own staged job',
    );
    invariant(
        await $reports->clear() === 1,
        'Named Redis clears its staged job',
    );
    invariant(
        !await $reports->workOne(),
        'Other staged jobs stay out of reports',
    );
    invariant(await $imports->workOne(), 'Imports retains its staged job');
    invariant(await $legacy->workOne(), 'The default retains its legacy job');
    invariant(
        await $reportsLow->workOne(),
        'The other reports lane retains its staged job',
    );
    invariant(
        $received->value ===
            vec[
                'reports:report',
                'imports:import',
                'legacy:old',
                'reports-low:low',
            ],
        'The broker for each connection received its own original payload',
    );
    await redis_legacy_batch($db, $reports, $reportsLow, $imports);
    await (
        new \Illuminate\Queue\RedisQueue($reportsRedis, 'high')
    )->forgetFailed(null, \time());
    await redis_misrouted_batch($db, $reports, $reportsRedis);
}

async function redis_legacy_batch(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $reports,
    Hacklar\JobQueue $reportsLow,
    Hacklar\JobQueue $imports,
): Awaitable<void> {
    $rejected = new \HH\Lib\Ref(true);
    $reports->register('legacy.batch', async $_ ==> {
        if ($rejected->value)
            throw new Hacklar\FailJob('First delivery failed');
    });
    $groups = $reports->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[shape('name' => 'legacy.batch', 'payload' => '')],
        null,
        null,
        shape('allow_failures' => true),
    );
    $row = (
        await $db->execute(
            Hacklar\Sql::raw(
                'SELECT queue_route FROM lara_job_groups WHERE id = ',
            )
                ->then(Hacklar\Sql::value($id)),
        )
    )['rows'][0] ??
        null;
    $legacyRoute = \hash('sha256', 'lara_queue_outbox:high') as string;
    invariant(
        ($row['queue_route'] ?? null) ===
            \hash('sha256', $legacyRoute.':reports'),
        'Named batch fingerprints still match pre-isolation group history',
    );
    await expect_job_failure<Hacklar\FailJob>($reports);
    $rejected->value = false;
    invariant(
        await $imports->groups()->retryFailed($id) === 0,
        'A different connection cannot retry the batch on the same lane',
    );
    invariant(
        await $reportsLow->groups()->retryFailed($id) === 0,
        'A different lane cannot retry the batch on the same connection',
    );
    invariant(await $groups->retryFailed($id) === 1, 'Retry the named batch');
    invariant(await $reports->workOne(), 'Relay the retry to named Redis');
    $finished = (await $groups->progress($id)) as nonnull;
    invariant(
        $finished['completed'] === 1 &&
            $finished['failed'] === 0 &&
            $finished['finished'],
        'The original connection and lane complete the retry',
    );
}

async function redis_misrouted_batch(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $reports,
    Hacklar\Redis $broker,
): Awaitable<void> {
    $handled = new \HH\Lib\Ref(0);
    $reports->register('alias.batch', async $_ ==> {
        $handled->value++;
    });
    $groups = $reports->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[shape('name' => 'alias.batch', 'payload' => '')],
    );
    $transport = new \Illuminate\Queue\RedisQueue($broker, 'high', 'reports');
    await $transport->outbox()->relay($db, $transport);
    $alias = $reports->forGroupRoute('reports-alias', null);
    invariant(
        await $alias->workOne(),
        'Alias receives the shared broker message',
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $handled->value === 0 && $progress['completed'] === 0,
        'A worker on the wrong queue connection leaves the batch pending',
    );
    await \HH\Asio\usleep(1100000);
    invariant(
        await $reports->workOne(),
        'The intended worker reclaims the job',
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $handled->value === 1 &&
            $progress['completed'] === 1 &&
            $progress['finished'],
        'The intended connection completes the batch after the wrong receipt',
    );
}

async function redis_subscriptions(
    Hacklar\Redis $redis,
    string $id,
): Awaitable<void> {
    $channel = $redis->key('events', $id.':created');
    $second = $redis->key('events', $id.':updated');
    $pattern = $redis->key('events', $id.':*');
    $binary = "\x00\xffbody\r\n";
    $subscriber = await $redis->subscribe(vec[$channel, $second, $channel]);
    try {
        $glob = await $redis->subscribe(vec[$pattern], true);
        try {
            invariant(
                await $redis->publish($channel, $binary) === 2,
                'Both subscriptions received the publish',
            );
            invariant(
                await $subscriber->next() ===
                    shape(
                        'channel' => $channel,
                        'pattern' => null,
                        'payload' => $binary,
                    ),
                'Exact subscription preserves message bytes',
            );
            invariant(
                await $glob->next() ===
                    shape(
                        'channel' => $channel,
                        'pattern' => $pattern,
                        'payload' => $binary,
                    ),
                'Pattern subscription preserves the matching pattern',
            );
            await $redis->publish($second, 'next');
            $message = await $subscriber->next();
            invariant(
                ($message['channel'] ?? null) === $second,
                'One connection can subscribe to multiple channels',
            );
        } finally {
            $glob->close();
        }
    } finally {
        $subscriber->close();
    }
    invariant(
        await $subscriber->next() is null,
        'Closed subscription reaches EOF',
    );
    $worker = await $redis->dedicated();
    $list = $redis->key('lists', $id);
    try {
        concurrent {
            $item = await $worker->request(vec['BLPOP', $list, '3']);
            $length = await $redis->command(vec['RPUSH', $list, $binary]);
        }
        invariant(
            $item === vec[$list, $binary] && $length === 1,
            'Blocking commands leave the publisher connection available',
        );
        invariant(
            await $worker->request(vec['PING']) === 'PONG',
            'Dedicated connection can be reused',
        );
    } finally {
        $worker->close();
        await $redis->command(vec['DEL', $list]);
    }
}

async function redis_cluster(string $hosts, string $id): Awaitable<void> {
    $cluster =
        Hacklar\Redis::cluster(\HH\Lib\Str\split($hosts, ','), 'test:'.$id.':');
    $left = $cluster->key('{group-a}', 'counter');
    $right = $cluster->key('{group-a}', 'other');
    $different = $cluster->key('{group-b}', 'counter');
    try {
        invariant(
            await $cluster->command(vec['SET', $left, '5']) === 'OK',
            'Cluster routes a write to its primary',
        );
        invariant(
            await $cluster->pipeline(
                vec[
                    vec['INCR', $left],
                    vec['SET', $right, '7'],
                    vec['MGET', $left, $right],
                ],
                true,
            ) ===
                vec[6, 'OK', vec['6', '7']],
            'Transactions with a shared hash tag run on the same primary',
        );
        invariant(
            await $cluster->command(vec['SET', $different, '8']) === 'OK',
            'Different tags route independently',
        );
        try {
            await $cluster->pipeline(
                vec[vec['INCR', $left], vec['INCR', $different]],
                true,
            );
            invariant_violation('Different hash slots unexpectedly merged');
        } catch (\HH\InvariantException $error) {
            invariant(
                $error->getMessage() ===
                    'Redis Cluster commands must use one hash slot',
                'Unexpected cross-slot error',
            );
        }
        invariant(
            await $cluster->command(vec['GET', $left]) === '6',
            'Cross-slot transaction has no effects',
        );
        invariant(
            await $cluster->pipeline(vec[
                vec['GET', $left],
                vec['GET', $different],
                vec['PING'],
                vec['GET', $right],
            ]) ===
                vec['6', '8', 'PONG', '7'],
            'Ordered nontransactional pipeline can span cluster primaries',
        );
        invariant(
            await $cluster->command(vec['EVAL', 'return 42', '0']) === 42,
            'Keyless Redis Cluster Lua command',
        );
        $connection = await $cluster->dedicated($different);
        try {
            invariant(
                await $connection->request(vec['GET', $different]) === '8',
                'Dedicated connection pins the key owner',
            );
        } finally {
            $connection->close();
        }
        $queue = new \Illuminate\Queue\RedisQueue($cluster);
        await $queue->publish($id, 'cluster-test', 'contents', 0);
        $job = await $queue->claim();
        invariant(
            $job is nonnull && $job['payload'] === 'contents',
            'Queue Lua scripts work in Redis Cluster',
        );
        await $queue->finish($job, null);
    } finally {
        await $cluster->command(vec['DEL', $left, $right]);
        await $cluster->command(vec['DEL', $different]);
    }
}

async function redis_subscription_reconnect(
    Hacklar\Redis $control,
    Hacklar\Redis $client,
    string $label,
): Awaitable<void> {
    $subscriber = await $client->subscribe(vec[$label], false);
    try {
        // The fixture gives this subscriber a unique name, so the test closes
        // exactly its socket rather than affecting other clients of the server.
        $lines = await $control->command(
            vec['CLIENT', 'LIST', 'TYPE', 'pubsub'],
        ) as string;
        $id = null;
        foreach (\HH\Lib\Str\split($lines, "\n") as $line) {
            if (
                !\HH\Lib\C\contains(
                    \HH\Lib\Str\split($line, ' '),
                    'name='.$label,
                )
            )
                continue;
            $match = \HH\Lib\Regex\first_match($line, re'/^id=([0-9]+) /');
            $id = $match is null ? null : $match[1];
            break;
        }
        invariant($id is nonnull, 'Named Redis subscriber is visible');
        invariant(
            await $control->command(vec['CLIENT', 'KILL', 'ID', $id]) === 1,
            'Subscriber socket closed',
        );
        $next = $subscriber->next();
        $published = false;
        for ($attempt = 0; $attempt < 100; $attempt++) {
            if (await $control->publish($label, 'after reconnect') === 1) {
                $published = true;
                break;
            }
            await \HH\Asio\usleep(20000);
        }
        invariant($published, 'Subscriber reconnected');
        $message = await $next;
        invariant(
            ($message['payload'] ?? null) === 'after reconnect',
            'Resubscribed after losing its connection',
        );
        $pending = $subscriber->next();
        $subscriber->close();
        invariant(
            await $pending is null,
            'Closing a subscription ends a pending read',
        );
    } finally {
        $subscriber->close();
    }
}
