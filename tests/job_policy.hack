namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\C;

<<__EntryPoint>>
async function job_policy_tests(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $jobs = new Hacklar\JobQueue($db, null, null, null, 'priority');
        $attempts = new \HH\Lib\Ref(vec[]);
        $reported = new \HH\Lib\Ref(vec[]);
        $maximum = new \HH\Lib\Ref(2);
        $jobs->manage(
            'dynamic',
            async ($attempt, $payload) ==> {
                $attempts->value[] = tuple(
                    $attempt->id,
                    $attempt->name,
                    $attempt->connection,
                    $attempt->queue,
                    $attempt->number,
                    $payload,
                );
                throw new \DomainException('retryable');
            },
            $_ ==> shape('tries' => $maximum->value, 'backoff' => vec[1800, 0]),
            async ($attempt, $_, $error) ==> {
                $reported->value[] =
                    tuple($attempt->number, \get_class($error));
            },
        );
        $id = await $jobs->push('dynamic', 'body');
        await expect_job_failure<\DomainException>($jobs);
        invariant(
            (await $jobs->status())['delayed'] === 1 &&
                $reported->value === vec[],
            'Backoff delays another delivery',
        );
        invariant(!await $jobs->workOne(), 'Delayed retry remains queued');
        await $db->execute(
            Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0'),
        );
        $maximum->value = 3;
        await expect_job_failure<\DomainException>($jobs);
        await expect_job_failure<\DomainException>($jobs);
        invariant(
            $attempts->value ===
                vec[
                    tuple($id, 'dynamic', 'database', 'priority', 1, 'body'),
                    tuple($id, 'dynamic', 'database', 'priority', 2, 'body'),
                    tuple($id, 'dynamic', 'database', 'priority', 3, 'body'),
                ],
            'Attempt metadata and worker-time policy changes',
        );
        invariant(
            $reported->value === vec[tuple(3, nameof \DomainException)],
            'Only terminal failure calls callback',
        );
        invariant(
            ((await $jobs->failed())[0]['attempts'] ?? null) === 3,
            'Terminal failure retains actual attempts',
        );
        invariant(
            await $jobs->retry($id),
            'Retry resets the exhausted delivery',
        );
        await expect_job_failure<\DomainException>($jobs);
        invariant(
            (await $jobs->status())['delayed'] === 1,
            'Fresh retry uses first backoff again',
        );
        await $jobs->clear();

        $jobs->register(
            'release',
            async $_ ==> {
                throw new Hacklar\ReleaseJob(0);
            },
            vec[],
            shape('tries' => 2),
        );
        await $jobs->push('release', '');
        invariant(await $jobs->workOne(), 'Release first attempt');
        await expect_job_failure<Hacklar\JobAttemptsExhausted>($jobs);
        invariant(
            ((await $jobs->failed())[0]['attempts'] ?? null) === 2,
            'Release counts towards configured limit',
        );
        await $jobs->forgetFailed(null, \time());

        $runs = new \HH\Lib\Ref(0);
        $jobs->manage(
            'window',
            async ($attempt, $_) ==> {
                $runs->value++;
                if ($attempt->number === 1) throw new Hacklar\ReleaseJob(0);
                throw new \DomainException('limit unexpected errors');
            },
            $_ ==> shape(
                'tries' => 1,
                'retry_for' => 60,
                'max_errors' => 2,
                'backoff' => vec[0],
            ),
            async ($attempt, $_, $error) ==> {
                $reported->value[] =
                    tuple($attempt->number, \get_class($error));
            },
        );
        await $jobs->push('window', '');
        invariant(
            await $jobs->workOne(),
            'Retry window permits releases above tries',
        );
        await expect_job_failure<\DomainException>($jobs);
        invariant(
            (await $jobs->status())['ready'] === 1,
            'Release did not count as an error',
        );
        await expect_job_failure<\DomainException>($jobs);
        $status = await $jobs->status();
        invariant(
            $runs->value === 3 && $status['failed'] === 1,
            'Max errors exhausted the window',
        );

        $jobs->manage(
            'timeout',
            async ($attempt, $_) ==> await $attempt->pause(10000),
            $_ ==> shape('tries' => 1, 'timeout_ms' => 15),
        );
        await $jobs->push('timeout', '');
        $start = (float)\microtime(true);
        await expect_job_failure<Hacklar\JobTimeout>($jobs);
        invariant(
            (float)\microtime(true) - $start < 2.0,
            'Cooperative timeout interrupts sleep',
        );
        $jobs->register('delete', async $_ ==> {
            throw new Hacklar\DeleteJob();
        });
        await $jobs->push('delete', '');
        invariant(await $jobs->workOne(), 'Deleted job executed');
        invariant(
            (await $jobs->status())['failed'] === 2,
            'Delete skips failure recording',
        );
        $jobs->register('fatal', async $_ ==> {
            throw new Hacklar\FailJob('permanent');
        });
        await $jobs->push('fatal', '');
        await expect_job_failure<Hacklar\FailJob>($jobs);
        $failed = await $jobs->failed();
        invariant(
            C\any(
                $failed,
                $job ==> ($job['name'] ?? '') === 'fatal' &&
                    ($job['attempts'] ?? null) === 1,
            ),
            'Permanent failure stops at first attempt',
        );

        $jobs->register(
            'expired',
            async $_ ==> {
                invariant_violation('Expired job should not execute');
            },
            vec[],
            shape('retry_for' => 1),
        );
        await $jobs->push('expired', '');
        await $db->execute(
            Hacklar\Sql::raw(
                'UPDATE lara_jobs SET queued_at=0 WHERE failed_at IS NULL',
            ),
        );
        await expect_job_failure<Hacklar\JobAttemptsExhausted>($jobs);
        invariant(
            (await $jobs->status())['failed'] === 4,
            'Retry window expires even before first delivery',
        );
        await attempt_middleware_contract($db);
        await sync_dispatch_contract($db);
        await wake_delivery_contract($db, $jobs);
        echo
            "Queue retries, middleware, single attempts and terminal handlers passed\n";
    } finally {
        await $db->close();
    }
}

async function attempt_middleware_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $registry = new \Hacklar\QueueConnections('reporting');
    $packages = new Hacklar\Packages();
    $opened = new \HH\Lib\Ref(vec[]);
    $packages->add('vendor/reporting', shape(
        'queue_connections' => (\Hacklar\QueueConnections $connections) ==> {
            $connections->add(
                'reporting',
                (
                    \Illuminate\Database\Connection $_db,
                    string $queue,
                    bool $short,
                ) ==> {
                    $opened->value[] = tuple($queue, $short);
                    return null;
                },
                'maintenance',
            );
        },
    ));
    $packages->queueConnections($registry);
    $manager = $registry->manager();
    invariant(
        $manager->getDefaultDriver() === 'reporting' &&
            $manager->getName() === 'reporting' &&
            $manager->getName('sync') === 'sync' &&
            !$manager->connected() &&
            !$manager->connected('database') &&
            !$manager->connected('missing'),
        'The default is configured and no connection is resolved yet',
    );
    $manager->setDefaultDriver('database');
    invariant(
        $registry->select() === tuple('database', 'default'),
        'The extension and the transport manager share their default connection',
    );
    $manager->setDefaultDriver('reporting');
    invariant(
        $registry->select() === tuple('reporting', 'maintenance') &&
            $registry->select('reporting', 'express') ===
                tuple('reporting', 'express') &&
            $registry->select('database') === tuple('database', 'default') &&
            $opened->value === vec[],
        'Select an explicit lane or the connection default without opening it',
    );
    $jobs = $registry->open($db, null, null, null, true);
    invariant(
        $opened->value === vec[tuple('maintenance', true)] &&
            $manager->connected('reporting') &&
            !$manager->connected('database'),
        'Open the package connection with the selected lane and polling mode',
    );
    $calls = new \HH\Lib\Ref(vec[]);
    $failureCallbacks = new \HH\Lib\Ref(0);
    $events = new \HH\Lib\Ref(vec[]);
    $jobs->observe($event ==> {
        $events->value[] = tuple($event['queue'], $event['connection']);
    });
    $jobs->manage(
        'render',
        async ($attempt, $payload) ==> {
            $calls->value[] = tuple('handler', $attempt->number, $payload);
            if ($payload === 'broken')
                throw new \DomainException('broken report');
        },
        $_ ==> shape('tries' => 1),
        async ($_, $_payload, $_failure) ==> {
            $failureCallbacks->value++;
        },
        vec[
            async ($attempt, $payload, $next) ==> {
                $calls->value[] = tuple('before', $attempt->number, $payload);
                try {
                    await $next($attempt, $payload);
                } finally {
                    $calls->value[] =
                        tuple('after', $attempt->number, $payload);
                }
            },
            Hacklar\JobLocks::withoutOverlapping(
                new \Illuminate\Cache\DatabaseStore($db, 'cache'),
                $v ==> $v,
                60,
                25,
            ),
        ],
    );
    $held = new \Illuminate\Cache\DatabaseLock(
        $db,
        'cache_locks',
        'job:report',
        60,
    );
    invariant(await $held->acquire(), 'Job lock acquired');
    $result = await $jobs->attempt('render', 'report', 5);
    invariant(
        $result ===
            shape(
                'status' => Hacklar\JobAttemptStatus::RELEASED,
                'delay' => 25,
            ) &&
            $calls->value ===
                vec[tuple('before', 5, 'report'), tuple('after', 5, 'report')],
        'Held lock defers the handler and middleware receives the attempt number',
    );
    await $held->release();
    $runs = await $jobs->attempt('render', 'report', 6);
    invariant(
        $runs['status'] === Hacklar\JobAttemptStatus::SUCCEEDED &&
            \HH\Lib\C\contains($calls->value, tuple('handler', 6, 'report')),
        'An unblocked single attempt runs even beyond the configured budget',
    );
    $fault = await $jobs->attempt('render', 'broken');
    $status = await $jobs->status();
    invariant(
        $fault['status'] === Hacklar\JobAttemptStatus::FAILED &&
            ($fault['failure'] ?? null) is \DomainException &&
            $failureCallbacks->value === 0 &&
            $events->value === vec[] &&
            $status['failed'] === 0,
        'A single attempt reports a failure without settling a delivery',
    );
    $releasedLock = new \Illuminate\Cache\DatabaseLock(
        $db,
        'cache_locks',
        'job:broken',
        60,
    );
    invariant(await $releasedLock->acquire(), 'Job lock was released');
    await $releasedLock->release();
    await $jobs->push('render', 'working');
    $worked = await $jobs->workOne();
    invariant(
        $worked &&
            $events->value ===
                vec[
                    tuple('maintenance', 'reporting'),
                    tuple('maintenance', 'reporting'),
                ],
        'The worker runs the same middleware and reports the configured connection',
    );
    $jobs->register('drop', async $_ ==> {
        throw new Hacklar\DeleteJob();
    });
    invariant(
        (await $jobs->attempt('drop', ''))['status'] ===
            Hacklar\JobAttemptStatus::DELETED,
        'Delete is exposed as its own single-attempt outcome',
    );
}

async function sync_dispatch_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db);
    $notified = new \HH\Lib\Ref(0);
    $executed = new \HH\Lib\Ref(0);
    $jobs->manage(
        'transactional',
        async ($attempt, $payload) ==> {
            $executed->value++;
            invariant(
                $attempt->number === 1 && $attempt->connection === 'sync',
                'Direct dispatch has synchronous attempt metadata',
            );
            $tx = $attempt->transaction as nonnull;
            $cache = new \Illuminate\Cache\Repository(
                new \Illuminate\Cache\DatabaseStore($tx, 'cache'),
            );
            invariant(
                await $cache->get('sync-payload') === $payload,
                'Synchronous dispatch reads the caller’s uncommitted transaction',
            );
            await $cache->put('sync-written', 'yes', 60);
        },
        $_ ==> shape(),
    );
    try {
        await $db->transaction(async $tx ==> {
            $cache = new \Illuminate\Cache\Repository(
                new \Illuminate\Cache\DatabaseStore($tx, 'cache'),
            );
            await $cache->put('sync-payload', 'pending', 60);
            await $jobs->dispatchSync('transactional', 'pending', $tx);
            invariant(
                await $cache->get('sync-written') === 'yes',
                'The caller can read job writes immediately',
            );
            throw new \DomainException('Rollback fixture');
        });
    } catch (\DomainException $_) {
    }
    $persisted = await (
        new \Illuminate\Cache\Repository(
            new \Illuminate\Cache\DatabaseStore($db, 'cache'),
        )
    )->get('sync-written');
    invariant(
        $executed->value === 1 && $persisted is null,
        'Rolling back the caller rolls back synchronous job writes',
    );
    $jobs->manage(
        'fails-now',
        async ($_, $payload) ==> {
            throw new \DomainException($payload);
        },
        $_ ==> shape('tries' => 10),
        async ($attempt, $_, $error) ==> {
            if ($attempt->connection === 'sync' && $error is \DomainException)
                $notified->value++;
        },
    );
    try {
        await $jobs->dispatchSync('fails-now', 'testing');
        invariant_violation('Expected synchronous failure');
    } catch (\DomainException $failure) {
        invariant(
            $failure->getMessage() === 'testing',
            'Return the handler error',
        );
    }
    $fake = new \Illuminate\Support\Testing\Fakes\QueueFake($jobs);
    await $jobs->dispatchSync('transactional', 'captured');
    $record = \HH\Lib\C\firstx($fake->jobs());
    invariant(
        $record['connection'] === 'sync' &&
            $record['delay'] === 0 &&
            $notified->value === 1 &&
            $executed->value === 1,
        'Direct dispatch reports failures once and honors queue interception',
    );
}

async function expect_job_failure<<<__Enforceable>> reify T as \Throwable>(
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    try {
        await $jobs->workOne();
        invariant_violation('Expected job failure');
    } catch (\Throwable $error) {
        invariant($error is T, 'Unexpected job failure %s', \get_class($error));
    }
}

async function wake_delivery_contract(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
): Awaitable<void> {
    $runs = new \HH\Lib\Ref(0);
    $queue->workflowResult('wake-delivery', async ($flow, $input) ==> {
        $runs->value++;
        $signal = await $flow->waitFor('first');
        $message = await $flow->inbox('messages')->nextWithin(3600);
        invariant(
            $message is nonnull,
            'Inbox message should arrive before timeout',
        );
        return $input.':'.$signal.':'.$message;
    });
    $id = await $queue->startWorkflow('wake-delivery', 'start', null);
    invariant(await $queue->workOne(), 'Suspend for an external signal');
    $waiting = await \Laravel\Workflow\WorkflowRuns::find($db, $id);
    invariant(
        ($waiting['state'] ?? null) === 'waiting',
        'Signal wait is armed',
    );
    $incoming = new \Laravel\Workflow\Workflow($db, $id, true);
    await $incoming->signal('first', 'signalled');
    for ($i = 0; $i < 3 && $runs->value < 2; $i++)
        await $queue->workOne();
    $first = await \Laravel\Workflow\WorkflowRuns::activeWake($db, $id);
    invariant(
        $first is nonnull && $first !== $id,
        'Signal staged a fresh delivery',
    );
    $waiting = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
    $wait = (($waiting['waits'] ?? null) as vec<_>)[0] as dict<_, _>;
    invariant(
        $runs->value === 2 && ($wait['kind'] ?? null) === 'inbox',
        'The next delivery advanced to the inbox wait',
    );
    await $incoming->inbox('messages')->deliver('message-id', 'delivered');
    for ($i = 0; $i < 3 && $runs->value < 3; $i++)
        await $queue->workOne();
    $second = await \Laravel\Workflow\WorkflowRuns::activeWake($db, $id);
    $finished = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
    invariant(
        $second is nonnull &&
            $second !== $first &&
            $runs->value === 3 &&
            ($finished['state'] ?? null) === 'completed' &&
            ($finished['output'] ?? null) === 'start:signalled:delivered',
        'Inbox publication created its own fresh delivery and completed the run',
    );
}

async function durable_group_failure_contract(
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    $callbacks = new \HH\Lib\Ref<keyset<string>>(keyset[]);
    $jobs->register('group-fatal', async $_ ==> {
        throw new Hacklar\FailJob('Terminal group fixture');
    });
    $jobs->register('group-callback', async $kind ==> {
        invariant(
            !C\contains($callbacks->value, $kind),
            'Callback dispatch repeated',
        );
        $callbacks->value[] = $kind;
    });
    $group = $jobs->groups();
    $id = await $group->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[
            shape('name' => 'group-fatal', 'payload' => ''),
            shape('name' => 'group-callback', 'payload' => 'unexpected tail'),
        ],
        null,
        null,
        shape(
            'catch' =>
                vec[shape('name' => 'group-callback', 'payload' => 'catch')],
            'finally' =>
                vec[shape('name' => 'group-callback', 'payload' => 'finally')],
        ),
    );
    await expect_job_failure<Hacklar\FailJob>($jobs);
    $status = (await $group->progress($id)) as nonnull;
    invariant(
        $status['failed'] === 1 &&
            $status['finished'] &&
            $status['completed'] === 0,
        'Provider rejection settled the group and did not run the chain tail',
    );
    invariant(await $jobs->workOne(), 'Deliver a group callback');
    invariant(await $jobs->workOne(), 'Deliver the other group callback');
    invariant(
        C\count($callbacks->value) === 2 &&
            C\contains($callbacks->value, 'catch') &&
            C\contains($callbacks->value, 'finally'),
        'Provider failure stages catch and finally once',
    );
}

async function durable_batch_retry_contract(
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    $fail = new \HH\Lib\Ref(true);
    $outputs = new \HH\Lib\Ref<vec<string>>(vec[]);
    $jobs->register('batch-retry-item', async $value ==> {
        if ($value === 'retry' && $fail->value)
            throw new Hacklar\FailJob('First provider delivery fails');
        $outputs->value[] = $value;
    });
    $groups = $jobs->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('name' => 'batch-retry-item', 'payload' => 'untouched'),
            shape('name' => 'batch-retry-item', 'payload' => 'retry'),
        ],
        null,
        null,
        shape('allow_failures' => true),
    );
    $rejections = 0;
    for ($i = 0; $i < 2; $i++) {
        try {
            invariant(await $jobs->workOne(), 'Each batch member is delivered');
        } catch (Hacklar\FailJob $_) {
            $rejections++;
        }
    }
    $status = (await $groups->progress($id)) as nonnull;
    invariant(
        $rejections === 1 && $status['finished'] && $status['failed'] === 1,
        'Allowed-failure batch settled on the external transport',
    );
    $fail->value = false;
    invariant(
        await $groups->retryFailed($id) === 1,
        'Stage only the failed member',
    );
    invariant(await $groups->retryFailed($id) === 0, 'Do not stage it twice');
    invariant(
        await $jobs->workOne(),
        'Worker relays the replacement to the provider',
    );
    $finished = (await $groups->progress($id)) as nonnull;
    invariant(
        $finished['completed'] === 2 &&
            $finished['failed'] === 0 &&
            $finished['finished'] &&
            $outputs->value === vec['untouched', 'retry'],
        'Replacement delivery completes the batch with its successful sibling untouched',
    );
}

async function durable_group_member_policy_contract(
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    $visits = new \HH\Lib\Ref<dict<string, vec<(string, int)>>>(dict[]);
    $failures = new \HH\Lib\Ref<vec<(string, int, string)>>(vec[]);
    $batch = new \HH\Lib\Ref<?string>(null);
    $jobs->manage(
        'group-policy-item',
        async ($attempt, $payload) ==> {
            invariant(
                $attempt->name === 'group-policy-item' &&
                    $attempt->batchId() is nonnull &&
                    $attempt->batchId() === $batch->value,
                'Attempt carries the member name and batch',
            );
            $visits->value[$payload] ??= vec[];
            $visits->value[$payload][] = tuple($attempt->id, $attempt->number);
            if ($payload === 'fails')
                throw new \DomainException('Expected limited job failure');
            if ($payload === 'releases') {
                if ($attempt->number < 4) throw new Hacklar\ReleaseJob(0);
                $attempt->addToBatch(
                    vec[shape(
                        'name' => 'group-policy-item',
                        'payload' => 'added',
                    )],
                );
            }
        },
        $payload ==> shape('tries' => $payload === 'fails' ? 1 : 4),
        async ($attempt, $payload, $failure) ==> {
            invariant(
                $failure is \DomainException,
                'Only the terminal member error calls its hook',
            );
            $failures->value[] =
                tuple($attempt->id, $attempt->number, $payload);
        },
    );
    $groups = $jobs->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('name' => 'group-policy-item', 'payload' => 'releases'),
            shape('name' => 'group-policy-item', 'payload' => 'fails'),
        ],
        null,
        null,
        shape('allow_failures' => true),
    );
    $batch->value = $id;
    $errors = 0;
    for ($i = 0; $i < 6; $i++) {
        try {
            invariant(
                await $jobs->workOne(),
                'Expected a real provider group delivery',
            );
        } catch (\DomainException $_) {
            $errors++;
        }
    }
    $status = (await $groups->progress($id)) as nonnull;
    $releases = $visits->value['releases'] ?? vec[];
    $terminal = $visits->value['fails'] ?? vec[];
    $added = $visits->value['added'] ?? vec[];
    $physical = C\firstx($releases)[0];
    $failed = C\firstx($terminal)[0];
    invariant(
        $physical !== $failed &&
            $releases ===
                vec[
                    tuple($physical, 1),
                    tuple($physical, 2),
                    tuple($physical, 3),
                    tuple($physical, 4),
                ] &&
            $terminal === vec[tuple($failed, 1)] &&
            C\count($added) === 1 &&
            C\firstx($added)[1] === 1 &&
            $failures->value === vec[tuple($failed, 1, 'fails')] &&
            $errors === 1 &&
            $status['completed'] === 2 &&
            $status['failed'] === 1 &&
            $status['finished'],
        'The provider applies each member’s policy, attempt identity, and terminal hook',
    );
}

async function retry_delivery_contract(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
): Awaitable<void> {
    $runs = new \HH\Lib\Ref(0);
    $effects = new \HH\Lib\Ref(0);
    $fail = new \HH\Lib\Ref(true);
    $queue->workflowResult('retry-delivery', async ($flow, $input) ==> {
        invariant(
            $input === 'retained input',
            'Delivery recovers original input',
        );
        $runs->value++;
        $checkpoint = await $flow->step('durable', async $_ ==> {
            $effects->value++;
            return 'saved';
        });
        $work = await $flow->retryStep(
            'unstable',
            async ($_tx, $_attempt) ==> {
                if ($fail->value) throw new \DomainException('First run fails');
                return 'resumed';
            },
            1,
        );
        return $checkpoint.' '.$work;
    });
    $id = await $queue->startWorkflow('retry-delivery', 'retained input', null);
    await expect_job_failure<\Laravel\Workflow\PermanentStepFailure>($queue);
    invariant(
        ($runs->value === 1 && $effects->value === 1),
        'Initial delivery failed after checkpoint',
    );
    $failed = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
    invariant(
        ($failed['state'] ?? null) === 'failed',
        'Workflow failure is immediately terminal',
    );
    $fail->value = false;
    invariant(await $queue->retryWorkflow($id), 'Retry creates a new delivery');
    invariant(
        !await $queue->retryWorkflow($id),
        'A second retry does not enqueue another delivery',
    );
    invariant(
        await $queue->workOne(),
        'The fresh delivery continues the failed workflow',
    );
    $done = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
    invariant(
        ($done['state'] ?? null) === 'completed' &&
            ($done['output'] ?? null) === 'saved resumed' &&
            Hacklar\Value::integer($done['retry_count'] ?? 0) === 1 &&
            $runs->value === 2 &&
            $effects->value === 1,
        'Retry preserves completed steps and metadata: %s, runs %d, effects %d',
        \json_encode($done) as string,
        $runs->value,
        $effects->value,
    );
}

async function retry_policy_transport_contract(
    Hacklar\JobQueue $queue,
): Awaitable<void> {
    $attempts = new \HH\Lib\Ref(vec[]);
    $terminal = new \HH\Lib\Ref(0);
    $queue->manage(
        'policy-transport',
        async ($attempt, $payload) ==> {
            invariant(
                $payload === 'decoded input',
                'Provider preserves payload',
            );
            $attempts->value[] = $attempt->number;
            if ($attempt->number === 1) throw new Hacklar\ReleaseJob(0);
            throw new \DomainException('retry until fourth delivery');
        },
        $_ ==> shape('tries' => 4, 'backoff' => vec[0]),
        async ($attempt, $_payload, $_error) ==> {
            $terminal->value = $attempt->number;
        },
    );
    $id = await $queue->push('policy-transport', 'decoded input');
    invariant(
        await $queue->workOne(),
        'Regular release keeps provider job pending',
    );
    for ($i = 2; $i <= 4; $i++)
        await expect_job_failure<\DomainException>($queue);
    invariant(
        $attempts->value === vec[1, 2, 3, 4] && $terminal->value === 4,
        'Provider retains attempts through releases and retries',
    );
    invariant(
        await $queue->forgetFailed($id, \time()) === 1,
        'Terminal provider failure can be forgotten',
    );
}
