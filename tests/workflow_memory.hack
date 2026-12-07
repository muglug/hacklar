namespace Hacklar\Test;

use namespace HH\Lib\{File, Str};
use namespace Hacklar;
use type HH\Lib\Ref;

<<__EntryPoint>>
async function verify_workflow_memory_driver(): Awaitable<void> {
    using $file = File\temporary_file('larahack-memory-workflow-queue-');
    $path = $file->getHandle()->getPath();
    $app = await \App\connect(null, $path);
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $app,
            \App\migrations($app->dialect()),
        );
        if ($app->dialect() === Hacklar\Dialect::SQLITE) {
            // This SQLite file belongs to the fixture. Remove state tables to make
            // even accidental reads through the SQL workflow backend fail.
            foreach (portable_workflow_sql_state_tables() as $table) {
                await $app->execute(
                    Hacklar\Sql::raw('DROP TABLE ')->then(
                        Hacklar\Sql::identifier($table),
                    ),
                );
            }
        }
        $appWorker = await \App\connect(null, $path);
        try {
            $driver = new \Laravel\Workflow\MemoryWorkflowDriver();
            $lane = 'portable-workflows';
            $connections = new \Hacklar\QueueConnections('database', $lane);
            $connections->addWorkflowDriver('portable', $driver);
            $producer = $connections->open($app)
                ->withWorkflowDriver(
                    $connections->workflowDriver('portable'),
                    'portable',
                );
            $worker = $connections->open($appWorker)
                ->withWorkflowDriver(
                    $connections->workflowDriver('portable'),
                    'portable',
                );
            await memory_driver_replays_values($app, $producer, $worker, $lane);
            await memory_driver_recovers_timer($app, $appWorker);
            await memory_driver_fences_cancelled_steps($producer, $worker);
            await memory_driver_retires_broker_delivery($producer, $worker);
            await memory_driver_fences_expired_lease($app, $appWorker);
        } finally {
            await $appWorker->close();
        }
        if ($app->dialect() === Hacklar\Dialect::MYSQL) {
            foreach (portable_workflow_sql_state_tables() as $table) {
                $result = await $app->execute(
                    Hacklar\Sql::raw('SELECT 1 FROM ')
                        ->then(Hacklar\Sql::identifier($table))
                        ->then(Hacklar\Sql::raw(' LIMIT 1')),
                );
                invariant(
                    $result['rows'] === vec[],
                    'The memory driver wrote no rows to %s',
                    $table,
                );
            }
        }
        echo
            "Non-SQL workflow memory driver replay, timers, fencing, and queue integration passed\n";
    } finally {
        await $app->close();
    }
}

function portable_workflow_sql_state_tables(): vec<string> {
    return vec[
        'lara_workflow_signal_times',
        'lara_workflow_attributes',
        'lara_workflow_tokens',
        'lara_workflow_starts',
        'lara_workflow_dispatches',
        'lara_workflow_inputs',
        'lara_workflow_messages',
        'lara_workflow_steps',
        'lara_workflow_waits',
        'lara_workflow_wake_deliveries',
        'lara_workflow_deliveries',
        'lara_workflow_data',
        'lara_workflow_runs',
        'lara_retired_workflows',
        'lara_checkpoints',
    ];
}

async function memory_driver_replays_values(
    \Illuminate\Database\Connection $app,
    Hacklar\JobQueue $producer,
    Hacklar\JobQueue $worker,
    string $lane,
): Awaitable<void> {
    $calls = new Ref(0);
    $fail = new Ref(true);
    foreach (vec[$producer, $worker] as $queue) {
        $queue->workflowResult('portable.replay', async ($flow, $token) ==> {
            $saved = await $flow->valueStep('prepare', async () ==> {
                $calls->value++;
                return 'prepared';
            });
            $inbox = $flow->tokenInbox($token);
            $first = await $inbox->next();
            $second = await $inbox->next();
            if ($fail->value)
                throw new \Laravel\Workflow\PermanentStepFailure(
                    'Retry the memory run',
                );
            return Str\join(vec[$saved, $first, $second], '|');
        });
    }
    $token = 'portable ordered receipts';
    $run = await $producer->startWorkflow(
        'portable.replay',
        $token,
        null,
        dict[],
        false,
        null,
        vec[$token],
    );
    $queued = await $producer->inspectWorkflow($run);
    invariant(
        ($queued['state'] ?? null) === 'queued',
        'The producer sees its queued run in memory',
    );
    invariant(
        await split_store_queue_size($app, $lane) === 0,
        'Starting records a driver intent before app delivery',
    );
    invariant(
        await $producer->waitingWorkflow($token) is null,
        'An early claim is not a wait',
    );
    assert_token_resume(
        await $producer->resumeWorkflow($token, 'first', 'receipt-1'),
        \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
        $run,
    );
    $duplicate = await $producer->resumeWorkflow($token, 'first', 'receipt-1');
    invariant(
        $duplicate['run_id'] === $run,
        'Early repeated receipt reaches its owner once',
    );
    invariant(
        await $worker->workOne(),
        'The worker relays and reads the buffered input',
    );
    invariant(
        await $producer->waitingWorkflow($token) === $run,
        'The run still needs a second distinct receipt',
    );
    $waiting = await $producer->inspectWorkflow($run);
    invariant(
        ($waiting['waits'] ?? null) ===
            vec[dict[
                'kind' => 'token',
                'position_no' => 2,
                'deadline' => null,
                'name' => $token,
            ]],
        'Inspection exposes the outstanding portable token wait',
    );
    assert_token_resume(
        await $producer->resumeWorkflow($token, 'second', 'receipt-2'),
        \Laravel\Workflow\WorkflowResumeStatus::DUE,
        $run,
    );
    invariant(
        await $worker->workOne(),
        'The worker consumes the delivery and commits the terminal transition',
    );
    $failed = await $producer->inspectWorkflow($run);
    invariant(
        ($failed['state'] ?? null) === 'failed',
        'A permanent failure settles the driver run',
    );
    assert_token_resume(
        await $producer->resumeWorkflow($token, 'after failure'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    $fail->value = false;
    invariant(
        await $producer->retryWorkflow($run),
        'Operator retry finds the run in the driver',
    );
    await drain_split_workflow_queue($worker);
    $done = await $producer->inspectWorkflow($run);
    invariant(
        ($done['state'] ?? null) === 'completed' &&
            ($done['output'] ?? null) === 'prepared|first|second' &&
            $calls->value === 1,
        'Memory replay preserves the portable checkpoint and ordered receipts across retry',
    );
}

async function memory_driver_recovers_timer(
    \Illuminate\Database\Connection $app,
    \Illuminate\Database\Connection $appWorker,
): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', \time());
    $driver = new \Laravel\Workflow\MemoryWorkflowDriver($clock);
    $lane = 'portable-timers';
    $producer = (new Hacklar\JobQueue($app, null, null, null, $lane))
        ->withWorkflowDriver($driver, 'timer-test');
    $worker = (new Hacklar\JobQueue($appWorker, null, null, null, $lane))
        ->withWorkflowDriver($driver, 'timer-test');
    $attempts = new Ref<vec<int>>(vec[]);
    foreach (vec[$producer, $worker] as $queue) {
        $queue->workflowResult('portable.timer', async ($flow, $_input) ==> {
            await $flow->sleep('portable timer', 2);
            return await $flow->retryValueStep(
                'retry after timer',
                async (\Laravel\Workflow\StepAttempt $attempt) ==> {
                    $attempts->value[] = $attempt['attempt'];
                    if ($attempt['attempt'] === 1)
                        throw new \DomainException('Retry portable value');
                    return 'timer recovered';
                },
                2,
                vec[0],
            );
        });
    }
    $run = await $producer->startWorkflow('portable.timer', '', null);
    invariant(await $worker->workOne(), 'The portable timer suspends the run');
    await $worker->relayWorkflowDeliveries();
    invariant(
        await split_store_queue_size($app, $lane) > 0,
        'The app queue holds the delayed delivery',
    );
    await $app->execute(
        Hacklar\Sql::raw('DELETE FROM lara_jobs WHERE queue_name = ')->then(
            Hacklar\Sql::value($lane),
        ),
    );
    $waiting = await $producer->inspectWorkflow($run);
    invariant(
        ($waiting['state'] ?? null) === 'waiting' &&
            ($waiting['resume_at'] ?? null) === $clock->timestamp() + 2 &&
            $attempts->value === vec[],
        'Sleeping did not execute its successor',
    );
    invariant(
        await $worker->recoverWorkflows(1, 60) === 0,
        'Recovering before the timer deadline does not stage the run',
    );
    $clock->advance(63);
    invariant(
        await $worker->recoverWorkflows(1, 60) === 1,
        'The memory driver identifies a due timer with a missing app job',
    );
    await drain_split_workflow_queue($worker);
    $done = await $producer->inspectWorkflow($run);
    invariant(
        ($done['output'] ?? null) === 'timer recovered' &&
            $attempts->value === vec[1, 2],
        'Timer recovery executes the portable value step with its tracked retry budget',
    );
}

async function memory_driver_fences_cancelled_steps(
    Hacklar\JobQueue $producer,
    Hacklar\JobQueue $worker,
): Awaitable<void> {
    $entered = new Ref(false);
    $returned = new Ref(false);
    foreach (vec[$producer, $worker] as $queue) {
        $queue->workflowResult('portable.fenced', async ($flow, $_input) ==> {
            $value = await $flow->valueStep('external effect', async () ==> {
                $entered->value = true;
                invariant(
                    await $producer->cancelWorkflow(
                        $flow->id,
                        'cancel the current advance',
                    ),
                    'Operator cancels during the portable step',
                );
                return 'obsolete value';
            });
            $returned->value = true;
            return $value;
        });
    }
    $id = await $producer->startWorkflow('portable.fenced', '', null);
    invariant(
        await $worker->workOne(),
        'The worker encounters cancellation inside its step',
    );
    $cancelled = await $producer->inspectWorkflow($id);
    invariant(
        $entered->value &&
            !$returned->value &&
            ($cancelled['state'] ?? null) === 'cancelled' &&
            ($cancelled['output'] ?? null) is null,
        'Cancellation invalidates the active worker before it can author a checkpoint or output',
    );
}

async function memory_driver_retires_broker_delivery(
    Hacklar\JobQueue $producer,
    Hacklar\JobQueue $worker,
): Awaitable<void> {
    $calls = new Ref(0);
    foreach (vec[$producer, $worker] as $queue) {
        $queue->workflowResult('portable.retire', async ($_flow, $input) ==> {
            $calls->value++;
            return $input;
        });
    }
    $started = await $producer->startUnique(
        'portable.retire',
        'unique memory run',
        'do not run',
    );
    $same = await $worker->startUnique(
        'portable.retire',
        'unique memory run',
        'duplicate',
    );
    invariant(
        !$started['existing'] &&
            $same['existing'] &&
            $same['id'] === $started['id'],
        'The active key is held in the shared driver',
    );
    invariant(
        await $worker->relayWorkflowDeliveries() === 1,
        'The app delivery already exists when the run is retired',
    );
    invariant(
        await $producer->cancelWorkflow($started['id']),
        'Cancel the already published workflow',
    );
    invariant(
        await $producer->pruneWorkflows(\time()) === 3,
        'Prune completed and cancelled driver runs',
    );
    invariant(
        await $producer->inspectWorkflow($started['id']) is null,
        'Prune removed the driver run',
    );
    await drain_split_workflow_queue($worker);
    invariant(
        $calls->value === 0,
        'The published stale job could not advance the pruned state',
    );

    $replacement = await $producer->startUnique(
        'portable.retire',
        'unique memory run',
        'replacement',
    );
    invariant(
        !$replacement['existing'] && $replacement['id'] !== $started['id'],
        'Retirement releases the active start key',
    );
    await drain_split_workflow_queue($worker);
    $once = await $producer->startOnce(
        'portable.retire',
        'permanent memory key',
        'permanent',
    );
    await drain_split_workflow_queue($worker);
    invariant(
        await $producer->startOnce(
            'portable.retire',
            'permanent memory key',
            'ignore',
        ) ===
            $once,
        'A permanent start key still resolves to its completed run',
    );
    invariant(
        !await $worker->workOne() && $calls->value === 2,
        'Only the two valid workflows advance',
    );
}

async function memory_driver_fences_expired_lease(
    \Illuminate\Database\Connection $app,
    \Illuminate\Database\Connection $appWorker,
): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', \time());
    $driver = new \Laravel\Workflow\MemoryWorkflowDriver($clock);
    $producer = (new Hacklar\JobQueue($app, null, null, null, 'portable-lease'))
        ->withWorkflowDriver($driver, 'lease-test');
    $worker =
        (new Hacklar\JobQueue($appWorker, null, null, null, 'portable-lease'))
            ->withWorkflowDriver($driver, 'lease-test');
    $attempts = new Ref(0);
    $accepted = new Ref<vec<string>>(vec[]);
    foreach (vec[$producer, $worker] as $queue) {
        $queue->workflowResult('portable.lease', async ($flow, $_input) ==> {
            $value = await $flow->valueStep(
                'late portable callback',
                async () ==> {
                    $attempts->value++;
                    if ($attempts->value !== 1) return 'fresh callback';
                    $active = (await $driver->find($flow->id)) as nonnull;
                    $clock->advance(120);
                    $successor = await $driver->claim(
                        $flow->id,
                        $active['physical'],
                        $active['generation'],
                        60,
                    );
                    invariant(
                        $successor['status'] ===
                            \Laravel\Workflow\DriverClaimStatus::CLAIMED,
                        'A successor takes the expired advance lease',
                    );
                    $replacement = await $driver->finish(
                        $flow->id,
                        $successor['lease'] as nonnull,
                        'waiting',
                        null,
                        null,
                        $clock->timestamp(),
                        vec[],
                    );
                    invariant(
                        $replacement is nonnull &&
                            $replacement['physical'] !== $active['physical'],
                        'The successor queues a fresh physical delivery',
                    );
                    return 'obsolete callback';
                },
            );
            $accepted->value[] = $value;
            return $value;
        });
    }
    $run = await $producer->startWorkflow('portable.lease', '', null);
    invariant(
        await $worker->workOne(),
        'The first worker enters the callback before the lease expires',
    );
    invariant(
        $accepted->value === vec[],
        'The original worker cannot checkpoint after lease takeover',
    );
    await drain_split_workflow_queue($worker);
    $done = await $producer->inspectWorkflow($run);
    invariant(
        $attempts->value === 2 &&
            $accepted->value === vec['fresh callback'] &&
            ($done['output'] ?? null) === 'fresh callback',
        'The replacement delivery uses a new callback result and completes exactly once',
    );
}
