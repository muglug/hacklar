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
        await expect_job_failure<
            \Illuminate\Queue\MaxAttemptsExceededException,
        >($jobs);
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
        await expect_job_failure<\Illuminate\Queue\TimeoutExceededException>(
            $jobs,
        );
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
            throw new \Illuminate\Queue\ManuallyFailedException('permanent');
        });
        await $jobs->push('fatal', '');
        await expect_job_failure<\Illuminate\Queue\ManuallyFailedException>(
            $jobs,
        );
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
        await expect_job_failure<
            \Illuminate\Queue\MaxAttemptsExceededException,
        >($jobs);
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
            async (
                \Illuminate\Queue\Jobs\Job $attempt,
                string $payload,
                Hacklar\ManagedJobHandler $next,
            ) ==> {
                // The lock key is the payload, under the shared job: prefix.
                $overlap = (
                    new \Illuminate\Queue\Middleware\WithoutOverlapping(
                        $payload,
                        25,
                        60,
                    )
                )
                    ->shared()
                    ->withPrefix('job:');
                await $overlap->handle($attempt, $payload, $next);
            },
        ],
    );
    \Illuminate\Container\Container::getInstance()
        ->instance<\Illuminate\Cache\Repository>(
            new \Illuminate\Cache\Repository(
                new \Illuminate\Cache\DatabaseStore($db, 'cache'),
            ),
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

async function durable_chain_failure_contract(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    $bus = bind_test_batches($db, $jobs);
    $caught = new \HH\Lib\Ref<vec<string>>(vec[]);
    \HackCompat\Bus\BatchCallbacks::registerChainCatch(
        'test.chain-catch',
        async $failure ==> {
            $caught->value[] = $failure->getMessage();
        },
    );
    $jobs->register('chain-fatal', async $_ ==> {
        throw new \Illuminate\Queue\ManuallyFailedException(
            'Terminal chain fixture',
        );
    });
    $jobs->register('chain-tail', async $_ ==> {
        invariant_violation('The chain tail must not run');
    });
    await $bus
        ->chain(vec[test_command('chain-fatal'), test_command('chain-tail')])
        ->catch('test.chain-catch')
        ->dispatch();
    await expect_job_failure<\Illuminate\Queue\ManuallyFailedException>($jobs);
    invariant(
        $caught->value === vec['Terminal chain fixture'],
        'Provider rejection runs the chain catch callback once',
    );
    invariant(!await $jobs->workOne(), 'The chain tail is never queued');
}

async function durable_batch_retry_contract(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    $bus = bind_test_batches($db, $jobs);
    $fail = new \HH\Lib\Ref(true);
    $outputs = new \HH\Lib\Ref<vec<string>>(vec[]);
    $callbacks = new \HH\Lib\Ref<vec<string>>(vec[]);
    foreach (vec['then', 'catch', 'finally'] as $kind)
        \HackCompat\Bus\BatchCallbacks::register(
            'test.batch-'.$kind,
            async ($_batch, $_failure) ==> {
                $callbacks->value[] = $kind;
            },
        );
    $jobs->register('batch-retry-item', async $value ==> {
        if ($value === 'retry' && $fail->value)
            throw new \Illuminate\Queue\ManuallyFailedException(
                'First provider delivery fails',
            );
        $outputs->value[] = $value;
    });
    $batch = await $bus->batch(vec[
        test_command('batch-retry-item', 'untouched'),
        test_command('batch-retry-item', 'retry'),
    ])
        ->allowFailures()
        ->then('test.batch-then')
        ->catch('test.batch-catch')
        ->finally('test.batch-finally')
        ->dispatch();
    $rejections = 0;
    for ($i = 0; $i < 2; $i++) {
        try {
            invariant(await $jobs->workOne(), 'Each batch job is delivered');
        } catch (\Illuminate\Queue\ManuallyFailedException $_) {
            $rejections++;
        }
    }
    $status = (await $batch->fresh()) as nonnull;
    invariant(
        $rejections === 1 &&
            $status->pendingJobs === 1 &&
            $status->failedJobs === 1 &&
            !$status->finished() &&
            C\count($status->failedJobIds) === 1 &&
            $callbacks->value === vec['catch', 'finally'],
        'Allowed-failure batch records the failure on the external transport',
    );
    $fail->value = false;
    $failedJob = C\firstx($status->failedJobIds);
    invariant(
        await $jobs->failedJobs()->retry($failedJob),
        'Retry the failed batch job',
    );
    invariant(
        !await $jobs->failedJobs()->retry($failedJob),
        'Do not retry it twice',
    );
    invariant(
        await $jobs->workOne(),
        'Worker relays the replacement to the provider',
    );
    $finished = (await $batch->fresh()) as nonnull;
    invariant(
        $finished->pendingJobs === 0 &&
            $finished->failedJobs === 1 &&
            $finished->failedJobIds === vec[] &&
            $finished->finished() &&
            $outputs->value === vec['untouched', 'retry'] &&
            $callbacks->value === vec['catch', 'finally', 'then'],
        'Replacement delivery completes the batch with its successful sibling untouched',
    );
}

async function durable_batch_job_policy_contract(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    $bus = bind_test_batches($db, $jobs);
    $visits = new \HH\Lib\Ref<dict<string, vec<(string, int)>>>(dict[]);
    $failures = new \HH\Lib\Ref<vec<(string, int, string)>>(vec[]);
    $batchId = new \HH\Lib\Ref<?string>(null);
    $jobs->manage(
        'batch-policy-item',
        async ($attempt, $payload) ==> {
            invariant(
                $attempt->name === 'batch-policy-item' &&
                    $attempt->batchId() is nonnull &&
                    $attempt->batchId() === $batchId->value,
                'Attempt carries the job name and batch',
            );
            $visits->value[$payload] ??= vec[];
            $visits->value[$payload][] = tuple($attempt->id, $attempt->number);
            if ($payload === 'fails')
                throw new \DomainException('Expected limited job failure');
            if ($payload === 'releases') {
                if ($attempt->number < 4) throw new Hacklar\ReleaseJob(0);
                $batch = (await $attempt->batch()) as nonnull;
                await $batch->add(
                    vec[test_command('batch-policy-item', 'added')],
                );
            }
        },
        $payload ==> shape('tries' => $payload === 'fails' ? 1 : 4),
        async ($attempt, $payload, $failure) ==> {
            invariant(
                $failure is \DomainException,
                'Only the terminal job error calls its hook',
            );
            $failures->value[] =
                tuple($attempt->id, $attempt->number, $payload);
        },
    );
    $batch = await $bus->batch(vec[
        test_command('batch-policy-item', 'releases'),
        test_command('batch-policy-item', 'fails'),
    ])
        ->allowFailures()
        ->dispatch();
    $batchId->value = $batch->id;
    $errors = 0;
    for ($i = 0; $i < 6; $i++) {
        try {
            invariant(
                await $jobs->workOne(),
                'Expected a real provider batch delivery',
            );
        } catch (\DomainException $_) {
            $errors++;
        }
    }
    $status = (await $batch->fresh()) as nonnull;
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
            $status->totalJobs === 3 &&
            $status->processedJobs() === 2 &&
            $status->failedJobs === 1 &&
            $status->failedJobIds === vec[$failed] &&
            !$status->finished(),
        'The provider applies each batch job’s policy, attempt identity, and terminal hook',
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
