namespace Hacklar\Test;

use namespace HH\Lib\{C, Str, Vec};
use namespace Hacklar;
use type HH\Lib\Ref;

<<__EntryPoint>>
async function group_tests(): Awaitable<void> {
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $connection = $mysql
        ? \App\connect()
        : \Illuminate\Database\Connectors\SQLiteConnector::connect(':memory:');
    $db = await $connection;
    try {
        if ($mysql) {
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE lara_jobs (id CHAR(48) PRIMARY KEY, queue_name VARCHAR(100) NOT NULL, name VARCHAR(160) NOT NULL, payload TEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL, reserved INTEGER NOT NULL DEFAULT 0, queued_at BIGINT, failed_at BIGINT)',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE lara_job_groups (id CHAR(48) PRIMARY KEY, mode VARCHAR(10) NOT NULL, cancelled INTEGER NOT NULL)',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE lara_job_items (group_id CHAR(48) NOT NULL, position_no INTEGER NOT NULL, name VARCHAR(160) NOT NULL, payload MEDIUMTEXT NOT NULL, completed INTEGER NOT NULL, has_error INTEGER NOT NULL, PRIMARY KEY(group_id,position_no))',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE lara_job_group_history (id CHAR(48) PRIMARY KEY, touched BIGINT NOT NULL, finished INTEGER NOT NULL, completion_job VARCHAR(160), completion_payload MEDIUMTEXT)',
            ));
            foreach (
                \App\Migrations\m_038_job_group_failures($db->dialect()) as $sql
            )
                await $db->execute($sql);
            foreach (
                \App\Migrations\m_039_job_group_retries($db->dialect()) as $sql
            )
                await $db->execute($sql);
            foreach (
                \App\Migrations\m_042_job_group_delivery($db->dialect()) as $sql
            )
                await $db->execute($sql);
            foreach (
                \App\Migrations\m_043_job_group_routes($db->dialect()) as $sql
            )
                await $db->execute($sql);
            foreach (
                \App\Migrations\m_044_job_group_graph($db->dialect()) as $sql
            )
                await $db->execute($sql);
            foreach (
                \App\Migrations\m_045_job_group_order($db->dialect()) as $sql
            )
                await $db->execute($sql);
        } else
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                \App\migrations(),
            );
        $seen = new \HH\Lib\Ref<vec<string>>(vec[]);
        $fail = new \HH\Lib\Ref(true);
        $worker = () ==> {
            $jobs = new Hacklar\JobQueue($db);
            $jobs->register('item', async $value ==> {
                if ($value === 'two' && $fail->value)
                    throw new \DomainException('try again');
                $seen->value[] = $value;
            });
            return $jobs;
        };
        $groups = $worker()->groups();
        $entries = vec[
            shape('name' => 'item', 'payload' => 'one'),
            shape('name' => 'item', 'payload' => 'two'),
            shape('name' => 'item', 'payload' => 'three'),
        ];
        $id = await $groups->dispatch(Hacklar\JobGroupMode::CHAIN, $entries);
        await $db->execute(
            Hacklar\Sql::raw(
                'UPDATE lara_job_groups SET allow_failures = NULL WHERE id = ',
            )
                ->then(Hacklar\Sql::value($id)),
        );
        invariant(await $worker()->workOne(), 'First item');
        try {
            await $worker()->workOne();
            throw new \LogicException('Expected failure');
        } catch (\DomainException $_) {
        }
        $status = (await $groups->progress($id)) as nonnull;
        invariant(
            $status['completed'] === 1 &&
                $status['errors'] === 1 &&
                $status['total'] === 3,
            'Failure progress persisted',
        );
        invariant(
            !(await $worker()->workOne()),
            'Chain waits for preceding job retry',
        );
        await $db->execute(
            Hacklar\Sql::raw(
                'UPDATE lara_jobs SET available = 0, attempts = 2',
            ),
        );
        await expect_job_failure<\DomainException>($worker());
        $legacy = (await $groups->progress($id)) as nonnull;
        invariant(
            !$legacy['finished'] &&
                $legacy['failed'] === 0 &&
                $legacy['errors'] === 1,
            'A group staged before this migration remains open after exhaustion',
        );
        $fail->value = false;
        await $db->execute(Hacklar\Sql::raw(
            'UPDATE lara_jobs SET available = 0, attempts = 0, failed_at = NULL',
        ));
        invariant(await $worker()->workOne(), 'Retry item');
        invariant(await $worker()->workOne(), 'Final item');
        $status = (await $groups->progress($id)) as nonnull;
        invariant(
            $seen->value === vec['one', 'two', 'three'] &&
                $status['completed'] === 3 &&
                $status['errors'] === 0,
            'Ordered completion',
        );
        $batch = await $groups->dispatch(
            Hacklar\JobGroupMode::BATCH,
            $entries,
            null,
            null,
            shape(
                'finally' =>
                    vec[shape('name' => 'item', 'payload' => 'cancelled')],
            ),
        );
        invariant(await $worker()->workOne(), 'First batch item');
        invariant(await $groups->cancel($batch), 'Cancel batch');
        invariant(!await $groups->cancel($batch), 'Cancellation settles once');
        do {
            $ran = await $worker()->workOne();
        } while ($ran);
        $status = (await $groups->progress($batch)) as nonnull;
        invariant(
            $status['cancelled'] &&
                $status['finished'] &&
                $status['completed'] === 1 &&
                C\count($seen->value) === 5 &&
                $seen->value[4] === 'cancelled',
            'Pending items skipped and cancellation final callback ran once',
        );
        $extended = await $groups->dispatch(
            Hacklar\JobGroupMode::CHAIN,
            vec[$entries[0]],
            shape('name' => 'item', 'payload' => 'finished'),
        );
        await $groups->append($extended, vec[$entries[2]]);
        do {
            $worked = await $worker()->workOne();
        } while ($worked);
        invariant(
            Vec\slice($seen->value, 5) === vec['one', 'three', 'finished'],
            'Appended items precede durable completion callback',
        );
        invariant(
            await $groups->prune(\time()) === 3,
            'Prune finished groups only',
        );
        invariant(
            await $groups->progress($extended) is null,
            'Pruned group removed',
        );
        await terminal_release_contract($db);
        await allowed_failure_batch_contract($db);
        await missing_group_model_contract($db);
        await group_chain_policy_contract($db);
        await group_batch_policy_contract($db);
        await group_retry_window_contract($db);
        await batch_growth_contract($db);
        await batch_attempt_cancellation_contract($db);
        await direct_group_lane_contract($db);
        if (!$mysql) await group_workflow_retry_contract($db);
    } finally {
        await $db->close();
    }
}

async function direct_group_lane_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $seen = new Ref<vec<(string, string)>>(vec[]);
    $registeredLane = new Ref('direct-policy');
    $entry = (string $name): Hacklar\GroupEntry ==>
        shape('name' => 'direct.route', 'payload' => $name);
    $worker = (string $lane) ==> {
        $queue = new Hacklar\JobQueue($db, null, null, null, $lane);
        $queue->manage(
            'direct.route',
            async ($attempt, $value) ==> {
                $seen->value[] = tuple($value, $attempt->queue);
                if ($value === 'add') {
                    $extra = $entry('addition with explicit lane');
                    $extra['queue'] = 'direct-batch-extra';
                    $attempt->addToBatch(
                        vec[$entry('addition with batch default'), $extra],
                    );
                }
            },
            $value ==> Str\starts_with($value, 'registered')
                ? shape('queue' => $registeredLane->value)
                : shape(),
        );
        return $queue;
    };
    $origin = $worker('direct-origin');
    $first = $entry('override');
    $first['queue'] = 'direct-first';
    $chain = await $origin->groups()->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[
            $first,
            $entry('registered destination'),
            $entry('origin fallback'),
        ],
        $entry('chain then'),
    );
    $registeredLane->value = 'direct-changed';
    await $origin->groups()->append($chain, vec[$entry('registered append')]);
    $ranEarly = await $origin->workOne();
    invariant(
        !$ranEarly,
        'The origin cannot claim a member from a different lane',
    );
    invariant(
        await $worker('direct-first')->workOne(),
        'The explicit lane runs first',
    );
    invariant(
        await $worker('direct-policy')->workOne(),
        'A staged member keeps its resolved lane',
    );
    invariant(
        await $origin->workOne(),
        'An unconfigured member uses the originating lane',
    );
    invariant(
        await $worker('direct-changed')->workOne(),
        'An appended member resolves its lane when appended',
    );
    invariant(
        await $origin->workOne(),
        'The chain callback uses the originating lane',
    );
    invariant(
        $seen->value ===
            vec[
                tuple('override', 'direct-first'),
                tuple('registered destination', 'direct-policy'),
                tuple('origin fallback', 'direct-origin'),
                tuple('registered append', 'direct-changed'),
                tuple('chain then', 'direct-origin'),
            ],
        'Named lanes persist on each job without requiring a catalog for direct SQL queues',
    );

    $seen->value = vec[];
    $starter = $entry('add');
    $starter['queue'] = 'direct-batch-start';
    $batch = await $origin->groups()->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[$starter, $entry('registered overridden by explicit group queue')],
        $entry('batch then'),
        null,
        shape('queue' => 'direct-batch-default'),
    );
    $batchDefault = $worker('direct-batch-default');
    invariant(
        await $batchDefault->workOne(),
        'Explicit group queue overrides a job default',
    );
    invariant(
        await $worker('direct-batch-start')->workOne(),
        'The other worker adds batch members',
    );
    invariant(
        await $batchDefault->workOne(),
        'Dynamic addition inherits the stored batch default',
    );
    invariant(
        await $worker('direct-batch-extra')->workOne(),
        'Dynamic addition can target its own lane',
    );
    invariant(
        await $origin->workOne(),
        'The last remote member stages the callback on the origin',
    );
    $done = (await $origin->groups()->progress($batch)) as nonnull;
    invariant(
        $done['finished'] &&
            $done['total'] === 4 &&
            $done['completed'] === 4 &&
            $seen->value ===
                vec[
                    tuple(
                        'registered overridden by explicit group queue',
                        'direct-batch-default',
                    ),
                    tuple('add', 'direct-batch-start'),
                    tuple(
                        'addition with batch default',
                        'direct-batch-default',
                    ),
                    tuple('addition with explicit lane', 'direct-batch-extra'),
                    tuple('batch then', 'direct-origin'),
                ],
        'A foreign member can add work without changing the stored defaults or callbacks',
    );

    $seen->value = vec[];
    $legacy = await $origin->groups()->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[$entry('legacy member')],
        $entry('legacy then'),
    );
    $match =
        Hacklar\Sql::raw(' WHERE id = ')->then(Hacklar\Sql::value($legacy));
    await $db->execute(
        Hacklar\Sql::raw(
            'UPDATE lara_job_groups SET origin_target = NULL, member_target = NULL, member_queue_explicit = NULL',
        )->then($match),
    );
    await $db->execute(
        Hacklar\Sql::raw(
            'UPDATE lara_job_items SET delivery_connection = NULL, delivery_queue = NULL, delivery_route = NULL WHERE group_id = ',
        )->then(Hacklar\Sql::value($legacy)),
    );
    $oldCallback = \json_encode(
        vec[vec['direct.route', \base64_encode('legacy finally')]],
    ) as string;
    await $db->execute(
        Hacklar\Sql::raw(
            'UPDATE lara_job_group_history SET completion_target = NULL, final_callbacks = ',
        )->then(Hacklar\Sql::value($oldCallback))
            ->then($match),
    );
    for ($i = 0; $i < 3; $i++)
        invariant(
            await $origin->workOne(),
            'An older row remains runnable after 043',
        );
    invariant(
        C\first($seen->value) === tuple('legacy member', 'direct-origin') &&
            C\contains($seen->value, tuple('legacy then', 'direct-origin')) &&
            C\contains($seen->value, tuple('legacy finally', 'direct-origin')),
        'Legacy member rows and callback payloads use their original queue',
    );
}

async function terminal_release_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db);
    $releases = new Ref(0);
    $callbacks = new Ref<vec<string>>(vec[]);
    $jobs->register('releasing-item', async $_ ==> {
        $releases->value++;
        throw new Hacklar\ReleaseJob(0);
    });
    $jobs->register('terminal-callback', async $payload ==> {
        $callbacks->value[] = $payload;
    });
    $callback = (string $payload) ==> shape(
        'name' => 'terminal-callback',
        'payload' => $payload,
    );
    $groups = $jobs->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[
            shape('name' => 'releasing-item', 'payload' => ''),
            $callback('skipped tail'),
        ],
        $callback('success'),
        null,
        shape(
            'catch' => vec[$callback("caught\0\xff")],
            'finally' => vec[$callback('finally')],
        ),
    );
    for ($attempt = 1; $attempt <= 2; $attempt++) {
        invariant(await $jobs->workOne(), 'Released group job can run again');
        $progress = (await $groups->progress($id)) as nonnull;
        invariant(
            $releases->value === $attempt &&
                $progress['failed'] === 0 &&
                !$progress['finished'] &&
                $callbacks->value === vec[],
            'Release within the retry budget does not settle a group',
        );
    }
    try {
        await $jobs->workOne();
        throw new \LogicException('Expected exhausted group delivery');
    } catch (Hacklar\JobAttemptsExhausted $_) {
    }
    $progress = (await $groups->progress($id)) as nonnull;
    $failures = await $groups->failures($id);
    invariant(
        $releases->value === 3 &&
            $progress['cancelled'] &&
            $progress['finished'] &&
            $progress['failed'] === 1 &&
            $progress['completed'] === 0 &&
            $failures ===
                vec[shape(
                    'position' => 0,
                    'name' => 'releasing-item',
                    'exception' => nameof Hacklar\JobAttemptsExhausted,
                )],
        'Exhausted release settles the chain and records its exception',
    );
    await $groups->failDelivery($id.':0', new \DomainException('Duplicate'));
    invariant(
        await $groups->retryFailed($id) === 0,
        'A failed chain cannot retry its skipped tail',
    );
    do {
        $ran = await $jobs->workOne();
    } while ($ran);
    invariant(
        C\count($callbacks->value) === 2 &&
            C\contains($callbacks->value, "caught\0\xff") &&
            C\contains($callbacks->value, 'finally'),
        'Only catch and finally run once with the original payload bytes',
    );
}

async function allowed_failure_batch_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db);
    $callbacks = new Ref<vec<string>>(vec[]);
    $recovery = new Ref(0);
    $jobs->register('batch-item', async $payload ==> {
        $required =
            dict['success' => 0, 'failure one' => 1, 'failure two' => 2];
        if ($recovery->value < $required[$payload])
            throw new Hacklar\FailJob('Expected permanent failure');
        $callbacks->value[] = $payload;
    });
    $jobs->register('batch-callback', async $payload ==> {
        $callbacks->value[] = $payload;
    });
    $callback = (string $payload) ==> shape(
        'name' => 'batch-callback',
        'payload' => $payload,
    );
    $groups = $jobs->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('name' => 'batch-item', 'payload' => 'failure one'),
            shape('name' => 'batch-item', 'payload' => 'failure two'),
            shape('name' => 'batch-item', 'payload' => 'success'),
        ],
        $callback('all succeeded'),
        null,
        shape(
            'allow_failures' => true,
            'catch' => vec[$callback('first catch'), $callback('second catch')],
            'finally' => vec[$callback('finally')],
        ),
    );
    $failures = await drain_batch($jobs);
    $progress = (await $groups->progress($id)) as nonnull;
    $positions = Vec\map(
        await $groups->failures($id),
        $failure ==> $failure['position'],
    );
    invariant(
        $progress['finished'] &&
            !$progress['cancelled'] &&
            $progress['failed'] === 2 &&
            $progress['completed'] === 1 &&
            $failures === 2 &&
            $positions === vec[0, 1] &&
            C\count($callbacks->value) === 4 &&
            C\contains($callbacks->value, 'success') &&
            C\contains($callbacks->value, 'first catch') &&
            C\contains($callbacks->value, 'second catch') &&
            C\contains($callbacks->value, 'finally'),
        'Allowing failures settles every item and dispatches each callback once',
    );

    $other = new Hacklar\JobQueue($db, null, null, null, 'other-batches');
    invariant(
        await $other->groups()->retryFailed($id) === 0,
        'Retry cannot move a batch to another queue',
    );
    $match = Hacklar\Sql::raw(' WHERE id = ')->then(Hacklar\Sql::value($id));
    $stored = (
        await $db->execute(
            Hacklar\Sql::raw('SELECT queue_route FROM lara_job_groups')->then(
                $match,
            ),
        )
    )['rows'][0];
    $route = ($stored['queue_route'] ?? null) as string;
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_job_groups SET queue_route = NULL')->then(
            $match,
        ),
    );
    invariant(
        await $groups->retryFailed($id) === 0,
        'Retry requires an authoritative original route',
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_job_groups SET queue_route = ')
            ->then(Hacklar\Sql::value($route))
            ->then($match),
    );

    $recovery->value = 1;
    $retries = await Vec\from_async(vec[
        $groups->retryFailed($id),
        $groups->retryFailed($id),
    ]);
    invariant(
        $retries[0] + $retries[1] === 2,
        'Competing operators requeue each failed item only once',
    );
    $stale = $id.':0';
    $old = await $jobs->enqueue($db, Hacklar\JobQueue::GROUP_JOB, $stale, 0);
    $current = $stale.':1';
    $found = await $groups->resolveMember($db, $current, $old);
    $skipped = await $groups->skipDelivery($current, $old);
    $failed = await $groups->failDelivery(
        $current,
        new Hacklar\FailJob('Obsolete physical delivery'),
        $old,
    );
    invariant(
        $found is null && !$skipped && !$failed,
        'A different physical delivery cannot settle the current generation',
    );
    await $db->execute(
        Hacklar\Sql::raw(
            'UPDATE lara_jobs SET attempts = 3, available = -1 WHERE id = ',
        )
            ->then(Hacklar\Sql::value($old)),
    );
    invariant(
        await $jobs->workOne(),
        'A stale exhausted delivery is acknowledged',
    );
    await $groups->failDelivery(
        $stale,
        new Hacklar\FailJob('Obsolete settlement'),
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        !$progress['finished'] &&
            $progress['failed'] === 0 &&
            $progress['completed'] === 1 &&
            C\count($callbacks->value) === 4,
        'A stale delivery cannot run, settle, or finish a retried member',
    );

    $again = await drain_batch($jobs);
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $again === 1 &&
            $progress['finished'] &&
            $progress['failed'] === 1 &&
            $progress['completed'] === 2 &&
            C\count($callbacks->value) === 6 &&
            C\contains($callbacks->value, 'failure one') &&
            !C\contains($callbacks->value, 'all succeeded'),
        'An incomplete recovery stages finally again and defers success',
    );
    $recovery->value = 2;
    invariant(
        await $groups->retryFailed($id) === 1,
        'Only the remaining failed sibling is retried',
    );
    $remaining = await drain_batch($jobs);
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $remaining === 0 &&
            $progress['finished'] &&
            $progress['failed'] === 0 &&
            $progress['completed'] === 3 &&
            C\count($callbacks->value) === 9 &&
            C\count(
                Vec\filter($callbacks->value, $item ==> $item === 'success'),
            ) ===
                1 &&
            C\count(
                Vec\filter(
                    $callbacks->value,
                    $item ==> $item === 'first catch',
                ),
            ) ===
                1 &&
            C\count(
                Vec\filter($callbacks->value, $item ==> $item === 'finally'),
            ) ===
                3 &&
            C\contains($callbacks->value, 'failure two') &&
            C\contains($callbacks->value, 'all succeeded'),
        'Recovery preserves successful siblings and runs success only after all succeed',
    );
    invariant(
        await $groups->retryFailed($id) === 0,
        'Nothing remains to retry',
    );
    invariant(
        await $groups->prune(\time()) === 2,
        'Failed chain and completed partial batch can be pruned',
    );
    $recovery->value = 0;
    $cancelled = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('name' => 'batch-item', 'payload' => 'failure one'),
            shape('name' => 'batch-item', 'payload' => 'success'),
        ],
        null,
        null,
        shape('allow_failures' => true),
    );
    $skipped = Hacklar\Sql::raw(' WHERE payload = ')->then(
        Hacklar\Sql::value($cancelled.':1'),
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = ')
            ->then(Hacklar\Sql::value(\time() + 120))
            ->then($skipped),
    );
    await expect_job_failure<Hacklar\FailJob>($jobs);
    invariant(
        await $groups->cancel($cancelled),
        'Cancel an open partial batch',
    );
    invariant(
        await $groups->retryFailed($cancelled) === 0,
        'A cancelled batch cannot retry failed or skipped members',
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0')->then($skipped),
    );
    invariant(await $jobs->workOne(), 'Acknowledge the skipped delivery');
    invariant(C\count($callbacks->value) === 9, 'Skipped member never ran');
}

async function drain_batch(Hacklar\JobQueue $jobs): Awaitable<int> {
    $failures = 0;
    while (true) {
        try {
            $ran = await $jobs->workOne();
            if (!$ran) return $failures;
        } catch (Hacklar\FailJob $_) {
            $failures++;
        }
    }
}

async function missing_group_model_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE lara_group_model_fixture (id INTEGER PRIMARY KEY)',
    ));
    await $db->execute(
        Hacklar\Sql::raw(
            'INSERT INTO lara_group_model_fixture (id) VALUES (7)',
        ),
    );
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'missing-group-models');
    $groups = $jobs->groups();
    $lookups = new Ref(0);
    $model = new Hacklar\JobModel<int, int>(
        'group fixture',
        $id ==> $id,
        $id ==> $id as int,
        async ($executor, $id) ==> {
            $lookups->value++;
            $rows = (
                await $executor->execute(
                    Hacklar\Sql::raw(
                        'SELECT id FROM lara_group_model_fixture WHERE id = ',
                    )
                        ->then(Hacklar\Sql::value($id)),
                )
            )['rows'];
            return C\is_empty($rows)
                ? null
                : Hacklar\Value::integer($rows[0]['id'] ?? null);
        },
    );
    $names = keyset['skippable-group-model', 'strict-group-model'];
    $job = new Hacklar\TypedJob('skippable-group-model', $model->required());
    $strict = new Hacklar\TypedJob('strict-group-model', $model->required());
    $unexpected = async (Hacklar\JobAttempt $_attempt, int $_value) ==> {
        throw
            new \LogicException('Missing models must never reach the handler');
    };
    $jobs->manageTyped(
        $job,
        $unexpected,
        $_ ==> shape('fail_when_missing_models' => false),
    );
    $hooks = new Ref(0);
    $jobs->manageTyped(
        $strict,
        $unexpected,
        $_ ==> shape('tries' => 3, 'fail_when_missing_models' => true),
        async ($_attempt, $_value, $_error) ==> {
            $hooks->value++;
        },
    );
    $outcomes = new Ref<vec<(string, int)>>(vec[]);
    $jobs->observe($event ==> {
        if (
            C\contains($names, $event['name']) &&
            C\contains(keyset['deleted', 'failed'], $event['phase'])
        )
            $outcomes->value[] = tuple($event['phase'], $event['attempt']);
    });
    $seen = new Ref<vec<string>>(vec[]);
    $jobs->register('record-group-model-callback', async $value ==> {
        $seen->value[] = $value;
    });
    $record = (string $value) ==> shape(
        'name' => 'record-group-model-callback',
        'payload' => $value,
    );
    $options = shape(
        'catch' => vec[$record('catch')],
        'finally' => vec[$record('finally')],
    );
    $chain = await $groups->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[$record('head'), $job->entry(7), $record('tail')],
        $record('then'),
        null,
        $options,
    );
    await $db->execute(
        Hacklar\Sql::raw('DELETE FROM lara_group_model_fixture'),
    );
    $encoded = $chain.':1';
    invariant(
        !await $groups->skipDelivery($encoded, $chain),
        'An unstaged chain tail cannot be settled by a physical delivery',
    );
    invariant(await $jobs->workOne(), 'Chain reaches its first item');
    $extra =
        await $jobs->enqueue($db, Hacklar\JobQueue::GROUP_JOB, $encoded, 0);
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = -1 WHERE id = ')
            ->then(Hacklar\Sql::value($extra)),
    );
    $skipped = await $groups->skipDelivery($encoded, $extra);
    $acknowledged = await $jobs->workOne();
    invariant(
        !$skipped && $acknowledged && $lookups->value === 0,
        'An unrelated delivery cannot skip or hydrate the pending member',
    );
    invariant(await drain_batch($jobs) === 0, 'Missing member skips the chain');
    $progress = (await $groups->progress($chain)) as nonnull;
    invariant(
        $progress['finished'] &&
            !$progress['cancelled'] &&
            $progress['completed'] === 3 &&
            $progress['errors'] === 0 &&
            $progress['failed'] === 0 &&
            $seen->value === vec['head', 'finally'] &&
            $outcomes->value === vec[tuple('deleted', 1)] &&
            $lookups->value === 1,
        'Skipping a required model locally ends the chain and runs Finally once',
    );

    $seen->value = vec[];
    $batch = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[$job->entry(7), $record('sibling')],
        $record('then'),
        null,
        $options,
    );
    invariant(
        await drain_batch($jobs) === 0,
        'Missing batch member is consumed',
    );
    $progress = (await $groups->progress($batch)) as nonnull;
    $failures = await $jobs->failed();
    invariant(
        $progress['finished'] &&
            !$progress['cancelled'] &&
            $progress['completed'] === 2 &&
            $progress['errors'] === 0 &&
            $progress['failed'] === 0 &&
            C\count($seen->value) === 3 &&
            C\contains($seen->value, 'sibling') &&
            C\contains($seen->value, 'then') &&
            C\contains($seen->value, 'finally') &&
            $outcomes->value ===
                vec[tuple('deleted', 1), tuple('deleted', 1)] &&
            $lookups->value === 2 &&
            $failures === vec[],
        'Batch siblings and successful callbacks complete without a failed job',
    );

    $seen->value = vec[];
    $failed = await $groups->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[$strict->entry(7), $record('tail')],
        $record('then'),
        null,
        $options,
    );
    await expect_job_failure<Hacklar\JobModelMissing>($jobs);
    invariant(
        await drain_batch($jobs) === 0,
        'Terminal group callbacks run once',
    );
    $progress = (await $groups->progress($failed)) as nonnull;
    $failedJobs = await $jobs->failed();
    invariant(
        $progress['finished'] &&
            $progress['cancelled'] &&
            $progress['failed'] === 1 &&
            $progress['errors'] === 1 &&
            C\count($seen->value) === 2 &&
            C\contains($seen->value, 'catch') &&
            C\contains($seen->value, 'finally') &&
            C\last($outcomes->value) === tuple('failed', 1) &&
            $lookups->value === 3 &&
            $hooks->value === 0 &&
            C\count($failedJobs) === 1 &&
            Hacklar\Value::integer($failedJobs[0]['attempts'] ?? null) === 1,
        'Opt-in missing model failure settles immediately without rehydrating',
    );

    $inline =
        new Hacklar\JobQueue($db, null, null, Hacklar\ImmediateQueue::SYNC);
    $inline->manageTyped(
        $job,
        $unexpected,
        $_ ==> shape('fail_when_missing_models' => false),
    );
    $seen->value = vec[];
    $inline->register('record-group-model-callback', async $value ==> {
        $seen->value[] = $value;
    });
    $groups = $inline->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[$job->entry(7), $record('tail')],
        $record('then'),
        null,
        $options,
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['finished'] &&
            $progress['completed'] === 2 &&
            $progress['errors'] === 0 &&
            $seen->value === vec['finally'] &&
            $lookups->value === 4,
        'Synchronous delivery uses the same missing-model group settlement',
    );
}

async function group_chain_policy_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'chain-policy');
    $calls = new Ref<vec<int>>(vec[]);
    $ids = new Ref<keyset<string>>(keyset[]);
    $tail = new Ref(false);
    $jobs->manage(
        'chain-managed',
        async ($attempt, $payload) ==> {
            invariant(
                $attempt->name === 'chain-managed' &&
                    $attempt->connection === 'database' &&
                    $attempt->queue === 'chain-policy' &&
                    $attempt->batchId() is null &&
                    $payload === 'extended',
                'Managed chain job receives true attempt metadata and original payload',
            );
            $calls->value[] = $attempt->number;
            $ids->value[] = $attempt->id;
            $lease = (
                await $db->execute(
                    Hacklar\Sql::raw(
                        'SELECT available, reserved FROM lara_jobs WHERE id = ',
                    )
                        ->then(Hacklar\Sql::value($attempt->id)),
                )
            )['rows'][0] ??
                null;
            invariant(
                Hacklar\Value::integer($lease['reserved'] ?? null) === 1 &&
                    Hacklar\Value::integer($lease['available'] ?? null) >=
                        \time() + 80,
                'Reservation includes the member timeout',
            );
            if ($attempt->number === 1) throw new Hacklar\ReleaseJob(7);
            if ($attempt->number < 4)
                throw new \DomainException('Retry chain job');
        },
        $payload ==> shape(
            'tries' => $payload === 'extended' ? 4 : 1,
            'backoff' => vec[19],
            'timeout_ms' => 90000,
        ),
    );
    $jobs->register('chain-tail', async $_ ==> {
        $tail->value = true;
    });
    $groups = $jobs->groups();
    $id = await $groups->dispatch(Hacklar\JobGroupMode::CHAIN, vec[
        shape('name' => 'chain-managed', 'payload' => 'extended'),
        shape('name' => 'chain-tail', 'payload' => ''),
    ]);
    $query = Hacklar\Sql::raw(' WHERE queue_name = ')->then(
        Hacklar\Sql::value('chain-policy'),
    );
    for ($number = 1; $number <= 3; $number++) {
        $started = \time();
        if ($number === 1)
            invariant(await $jobs->workOne(), 'First chain attempt released');
        else
            await expect_job_failure<\DomainException>($jobs);
        $row = (
            await $db->execute(
                Hacklar\Sql::raw(
                    'SELECT attempts, available, failed_at FROM lara_jobs',
                )
                    ->then($query),
            )
        )['rows'][0] ??
            null;
        $expectedDelay = $number === 1 ? 7 : 19;
        invariant(
            $row is nonnull &&
                Hacklar\Value::integer($row['attempts'] ?? null) === $number &&
                Hacklar\Value::integer($row['available'] ?? null) >=
                    $started + $expectedDelay &&
                Hacklar\Value::integer($row['available'] ?? null) <=
                    \time() + $expectedDelay &&
                ($row['failed_at'] ?? null) is null &&
                !$tail->value,
            'Release and backoff use the member policy and keep the chain waiting',
        );
        await $db->execute(
            Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0')->then(
                $query,
            ),
        );
    }
    invariant(await $jobs->workOne(), 'The member can succeed on attempt four');
    invariant(
        await $jobs->workOne(),
        'The tail runs when its predecessor succeeds',
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['finished'] &&
            $progress['completed'] === 2 &&
            !$progress['cancelled'] &&
            $tail->value &&
            $calls->value === vec[1, 2, 3, 4] &&
            C\count($ids->value) === 1,
        'A chain preserves the original delivery id across ordinary retries',
    );
}

async function group_batch_policy_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'batch-policy');
    $recover = new Ref(false);
    $calls = new Ref<vec<Hacklar\JobAttempt>>(vec[]);
    $failures = new Ref<vec<string>>(vec[]);
    $sibling = new Ref(0);
    $jobs->manage(
        'batch-managed',
        async ($attempt, $payload) ==> {
            invariant(
                $attempt->name === 'batch-managed' &&
                    $attempt->queue === 'batch-policy' &&
                    $payload === 'release',
                'Managed batch job receives its actual attempt context',
            );
            $calls->value[] = $attempt;
            if (!$recover->value) throw new Hacklar\ReleaseJob(0);
        },
        $payload ==> shape('tries' => $payload === 'release' ? 2 : 1),
        async ($attempt, $payload, $failure) ==> {
            invariant(
                $attempt->name === 'batch-managed' &&
                    $attempt->number === 2 &&
                    $attempt->queue === 'batch-policy' &&
                    $payload === 'release' &&
                    $failure is Hacklar\JobAttemptsExhausted,
                'Member hook receives the definitive failure at the correct attempt',
            );
            $failures->value[] = $attempt->id;
        },
    );
    $jobs->register('batch-sibling', async $_ ==> {
        $sibling->value++;
    });
    $groups = $jobs->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('name' => 'batch-managed', 'payload' => 'release'),
            shape('name' => 'batch-sibling', 'payload' => ''),
        ],
        null,
        null,
        shape('allow_failures' => true),
    );
    $exhausted = 0;
    while (true) {
        try {
            $ran = await $jobs->workOne();
            if (!$ran) break;
        } catch (Hacklar\JobAttemptsExhausted $_) {
            $exhausted++;
        }
    }
    $initial = $calls->value[0];
    invariant(
        $exhausted === 1 &&
            $sibling->value === 1 &&
            Vec\map($calls->value, $attempt ==> $attempt->number) ===
                vec[1, 2] &&
            $calls->value[1]->id === $initial->id &&
            $failures->value === vec[$initial->id],
        'Batch counts releases against the member budget and runs its hook once',
    );
    $recover->value = true;
    invariant(await $groups->retryFailed($id) === 1, 'One member was requeued');
    $old = await $jobs->enqueue($db, Hacklar\JobQueue::GROUP_JOB, $id.':0', 0);
    await $db->execute(
        Hacklar\Sql::raw(
            'UPDATE lara_jobs SET attempts = 3, available = -1 WHERE id = ',
        )
            ->then(Hacklar\Sql::value($old)),
    );
    invariant(await $jobs->workOne(), 'Acknowledge the obsolete delivery');
    invariant(await $jobs->workOne(), 'Execute the fresh member delivery');
    $retry = $calls->value[2];
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $retry->number === 1 &&
            $retry->id !== $initial->id &&
            $sibling->value === 1 &&
            $failures->value === vec[$initial->id] &&
            $progress['finished'] &&
            $progress['completed'] === 2,
        'Batch retry resets the attempt budget without rerunning completed siblings',
    );
}

async function group_retry_window_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'batch-window');
    $runs = new Ref<vec<int>>(vec[]);
    $failures = new Ref<vec<(string, int)>>(vec[]);
    $jobs->manage(
        'window-member',
        async ($attempt, $payload) ==> {
            invariant(
                $payload === 'after release',
                'Expired member cannot run',
            );
            $runs->value[] = $attempt->number;
            throw new Hacklar\ReleaseJob(0);
        },
        $_ ==> shape('retry_for' => 10),
        async ($attempt, $payload, $failure) ==> {
            invariant(
                $attempt->name === 'window-member' &&
                    $failure is Hacklar\JobAttemptsExhausted,
                'Expiry invokes the effective member hook',
            );
            $failures->value[] = tuple($payload, $attempt->number);
        },
    );
    $groups = $jobs->groups();
    $queued = \time();
    $id = await $groups->dispatch(Hacklar\JobGroupMode::BATCH, vec[
        shape('name' => 'window-member', 'payload' => 'before first claim'),
    ]);
    $match = Hacklar\Sql::raw(' WHERE queue_name = ')
        ->then(Hacklar\Sql::value('batch-window'))
        ->then(Hacklar\Sql::raw(' AND failed_at IS NULL'));
    $row = (
        await $db->execute(
            Hacklar\Sql::raw('SELECT queued_at FROM lara_jobs')->then($match),
        )
    )['rows'][0] ??
        null;
    invariant(
        Hacklar\Value::integer($row['queued_at'] ?? null) >= $queued,
        'Grouped SQL storage preserves the original enqueue time',
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET queued_at = 0')->then($match),
    );
    await expect_job_failure<Hacklar\JobAttemptsExhausted>($jobs);
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $failures->value === vec[tuple('before first claim', 1)] &&
            $progress['finished'] &&
            $progress['failed'] === 1,
        'A stale queue age settles the group without invoking the handler',
    );
    $released = await $groups->dispatch(Hacklar\JobGroupMode::BATCH, vec[
        shape('name' => 'window-member', 'payload' => 'after release'),
    ]);
    invariant(
        await $jobs->workOne(),
        'A member may release before its deadline',
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET queued_at = 0')->then($match),
    );
    await expect_job_failure<Hacklar\JobAttemptsExhausted>($jobs);
    $progress = (await $groups->progress($released)) as nonnull;
    invariant(
        $runs->value === vec[1] &&
            $failures->value ===
                vec[
                    tuple('before first claim', 1),
                    tuple('after release', 2),
                ] &&
            $progress['finished'] &&
            $progress['failed'] === 1,
        'Release keeps the original retry window and the next claim settles once',
    );
}

async function batch_growth_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'batch-growth');
    $batch = new Ref<?string>(null);
    $children = new Ref<vec<string>>(vec[]);
    $callbacks = new Ref<vec<string>>(vec[]);
    $jobs->manage(
        'split-import',
        async ($attempt, $_payload) ==> {
            invariant(
                $attempt->batchId() === $batch->value,
                'Starter receives its own batch ID',
            );
            if ($attempt->number < 3) {
                $attempt->addToBatch(vec[
                    shape(
                        'name' => 'import-piece',
                        'payload' => 'discarded piece',
                    ),
                ]);
                $attempt->cancelBatch();
                if ($attempt->number === 1) throw new Hacklar\ReleaseJob(0);
                throw new \DomainException('Retry the import starter');
            }
            $attempt->addToBatch(vec[
                shape('name' => 'import-piece', 'payload' => "piece\0\xff"),
            ]);
            $attempt->addToBatch(vec[
                shape('name' => 'import-piece', 'payload' => 'another piece'),
            ]);
        },
        $_ ==> shape('tries' => 3, 'backoff' => vec[0]),
    );
    $jobs->manage(
        'import-piece',
        async ($attempt, $payload) ==> {
            invariant(
                $attempt->batchId() === $batch->value,
                'Added jobs join the same batch',
            );
            $children->value[] = $payload;
        },
        $_ ==> shape(),
    );
    $jobs->register('import-callback', async $payload ==> {
        invariant(
            C\count($children->value) === 2,
            'New items finish before callbacks',
        );
        $callbacks->value[] = $payload;
    });
    $groups = $jobs->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[shape('name' => 'split-import', 'payload' => '')],
        shape('name' => 'import-callback', 'payload' => 'success'),
        null,
        shape(
            'finally' => vec[shape(
                'name' => 'import-callback',
                'payload' => 'finally',
            )],
        ),
    );
    $batch->value = $id;
    invariant(await $jobs->workOne(), 'Starter released its first attempt');
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['total'] === 1 &&
            !$progress['finished'] &&
            !$progress['cancelled'],
        'A release discards its additions and cancellation',
    );
    await expect_job_failure<\DomainException>($jobs);
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['total'] === 1 &&
            !$progress['finished'] &&
            !$progress['cancelled'],
        'A failure discards its additions and cancellation',
    );
    invariant(await $jobs->workOne(), 'Starter succeeded on its third attempt');
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['total'] === 3 &&
            $progress['completed'] === 1 &&
            !$progress['finished'] &&
            $callbacks->value === vec[],
        'The last original item keeps the batch open when it adds work',
    );
    $failures = await drain_batch($jobs);
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $failures === 0 &&
            $progress['finished'] &&
            $progress['completed'] === 3 &&
            C\contains($children->value, "piece\0\xff") &&
            C\contains($children->value, 'another piece') &&
            C\count($callbacks->value) === 2 &&
            C\contains($callbacks->value, 'success') &&
            C\contains($callbacks->value, 'finally'),
        'Added jobs complete with their byte payloads before batch callbacks',
    );
}

async function batch_attempt_cancellation_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'batch-attempt-cancel');
    $batch = new Ref<?string>(null);
    $seen = new Ref<vec<string>>(vec[]);
    $jobs->manage(
        'cancel-import',
        async ($attempt, $_payload) ==> {
            invariant(
                $attempt->batchId() === $batch->value,
                'Cancellation operates on the current batch',
            );
            $attempt->addToBatch(vec[
                shape('name' => 'cancel-callback', 'payload' => 'added item'),
            ]);
            $attempt->cancelBatch();
            throw new Hacklar\DeleteJob();
        },
        $_ ==> shape(),
    );
    $jobs->register('cancel-callback', async $payload ==> {
        $seen->value[] = $payload;
    });
    $groups = $jobs->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('name' => 'cancel-import', 'payload' => ''),
            shape('name' => 'cancel-callback', 'payload' => 'pending sibling'),
        ],
        shape('name' => 'cancel-callback', 'payload' => 'success'),
        null,
        shape(
            'finally' => vec[shape(
                'name' => 'cancel-callback',
                'payload' => 'finally',
            )],
        ),
    );
    $batch->value = $id;
    $pending = Hacklar\Sql::raw(' WHERE payload = ')->then(
        Hacklar\Sql::value($id.':1'),
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = ')
            ->then(Hacklar\Sql::value(\time() + 120))
            ->then($pending),
    );
    invariant(
        await $jobs->workOne(),
        'The cancelling member deleted its delivery',
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['total'] === 3 &&
            $progress['completed'] === 1 &&
            $progress['failed'] === 0 &&
            $progress['finished'] &&
            $progress['cancelled'],
        'Deleting commits the batch plan and makes added and pending items ineligible',
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0')->then($pending),
    );
    await $jobs->enqueue($db, Hacklar\JobQueue::GROUP_JOB, $id.':0', 0);
    $failures = await drain_batch($jobs);
    invariant(
        $failures === 0 && $seen->value === vec['finally'],
        'Cancelled batches skip every remaining item and run only finally once',
    );
}

async function group_workflow_retry_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db);
    $canFinish = new Ref(false);
    $processed = new Ref(0);
    $jobs->workflow('batch-workflow', async ($workflow, $payload) ==> {
        $checkpoint = await $workflow->step('committed work', async $_ ==> {
            $processed->value++;
            return $payload;
        });
        if (!$canFinish->value)
            throw new Hacklar\FailJob('Retry nested workflow');
        invariant($checkpoint === 'work', 'Restored the original step output');
    });
    $groups = $jobs->groups();
    $id = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[shape('name' => 'batch-workflow', 'payload' => 'work')],
        null,
        null,
        shape('allow_failures' => true),
    );
    await expect_job_failure<Hacklar\FailJob>($jobs);
    $canFinish->value = true;
    invariant(
        await $groups->retryFailed($id) === 1,
        'Requeued a failed workflow',
    );
    invariant(await $jobs->workOne(), 'Replayed the workflow');
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['completed'] === 1 && $processed->value === 1,
        'A new delivery reused the original workflow step checkpoints',
    );
}
