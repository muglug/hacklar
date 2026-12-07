namespace Hacklar\Test;

use namespace HH\Lib\{File, Str};
use namespace Hacklar;
use type HH\Lib\Ref;

final class AlternateWorkflowRollback extends \RuntimeException {}

<<__EntryPoint>>
async function verify_workflow_stores(): Awaitable<void> {
    using $appFile = File\temporary_file('larahack-workflow-queue-');
    using $stateFile = File\temporary_file('larahack-workflow-state-');
    $appPath = $appFile->getHandle()->getPath();
    $statePath = $stateFile->getHandle()->getPath();
    $app = await \App\connect(null, $appPath);
    try {
        $state = await connect_workflow_test_store($statePath);
        try {
            await \Illuminate\Database\Migrations\Migrator::run(
                $app,
                \App\migrations($app->dialect()),
            );
            await \Illuminate\Database\Migrations\Migrator::run(
                $state,
                \App\migrations($state->dialect()),
            );
            $appWorker = await \App\connect(null, $appPath);
            try {
                $stateWorker = await connect_workflow_test_store($statePath);
                try {
                    await alternate_workflow_store_contract(
                        $app,
                        $state,
                        $appWorker,
                        $stateWorker,
                    );
                } finally {
                    await $stateWorker->close();
                }
            } finally {
                await $appWorker->close();
            }
        } finally {
            await $state->close();
        }
        await in_process_memory_workflow_store($app);
    } finally {
        await $app->close();
    }
    echo
        "Separate workflow store, queue relay, retry, recovery and pruning passed\n";
}

async function in_process_memory_workflow_store(
    \Illuminate\Database\Connection $app,
): Awaitable<void> {
    $memory = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $memory,
            \App\migrations(),
        );
        $worker =
            (new Hacklar\JobQueue($app, null, null, null, 'memory-workflows'))
                ->withWorkflowStore($memory, 'memory');
        $worker->workflowResult('memory.wait', async ($flow, $token) ==> {
            return await $flow->waitForToken($token);
        });
        $token = 'in-process resume';
        $id = await $worker->startWorkflow('memory.wait', $token, null);
        invariant(
            await $worker->workOne(),
            'The worker suspends the in-memory run',
        );
        invariant(
            await $worker->waitingWorkflow($token) === $id,
            'The wait exists in the same injected SQLite memory store',
        );
        assert_token_resume(
            await $worker->resumeWorkflow($token, 'in-memory value'),
            \Laravel\Workflow\WorkflowResumeStatus::DUE,
            $id,
        );
        await drain_split_workflow_queue($worker);
        $run = await \Laravel\Workflow\WorkflowRuns::show($memory, $id);
        invariant(
            ($run['output'] ?? null) === 'in-memory value',
            'The same in-process store retains the completed output',
        );
        invariant(
            await \Laravel\Workflow\WorkflowRuns::find($app, $id) is null,
            'The app database held only the queue delivery',
        );
    } finally {
        await $memory->close();
    }
}

async function connect_workflow_test_store(
    string $path,
): Awaitable<\Illuminate\Database\Connection> {
    if (\App\setting('DB_CONNECTION', 'sqlite') !== 'mysql') {
        return await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            $path,
        );
    }
    return await \Illuminate\Database\Connectors\MySqlConnector::connect(
        \App\setting('DB_HOST', '127.0.0.1'),
        \Illuminate\Support\Env::integer('DB_PORT', 3306),
        \App\setting('LARA_TEST_WORKFLOW_DATABASE', 'larahack_workflow_test'),
        \App\setting('DB_USERNAME', ''),
        \App\setting('DB_PASSWORD', ''),
    );
}

async function split_store_queue_size(
    \Illuminate\Database\Connection $db,
    string $lane,
): Awaitable<int> {
    $data = await $db->execute(
        Hacklar\Sql::raw(
            'SELECT COUNT(*) AS deliveries FROM lara_jobs WHERE queue_name = ',
        )
            ->then(Hacklar\Sql::value($lane)),
    );
    return Hacklar\Value::integer($data['rows'][0]['deliveries'] ?? null);
}

async function alternate_workflow_store_contract(
    \Illuminate\Database\Connection $app,
    \Illuminate\Database\Connection $state,
    \Illuminate\Database\Connection $appWorker,
    \Illuminate\Database\Connection $stateWorker,
): Awaitable<void> {
    $lane = 'alternate-workflows';
    $producer = (new Hacklar\JobQueue($app, null, null, null, $lane))
        ->withWorkflowStore($state, 'alternate');
    $worker = (new Hacklar\JobQueue($appWorker, null, null, null, $lane))
        ->withWorkflowStore($stateWorker, 'alternate');
    $stepCalls = new Ref(0);
    $fail = new Ref(true);
    foreach (vec[$producer, $worker] as $queue) {
        $queue->workflowResult('alternate.approval', async ($flow, $token) ==> {
            $result = await $flow->step('prepare', async $tx ==> {
                $stepCalls->value++;
                await \Laravel\Workflow\WorkflowRuns::attributes(
                    $tx,
                    $flow->id,
                    dict['database' => 'alternate'],
                );
                return 'prepared';
            });
            $answer = await $flow->waitForToken($token);
            if ($fail->value)
                throw new \Laravel\Workflow\PermanentStepFailure(
                    'Intentional split-store failure',
                );
            return $result.'|'.$answer;
        });
        $queue->workflowResult('alternate.wait', async ($flow, $token) ==> {
            return await $flow->waitForToken($token);
        });
    }

    await alternate_store_rollback($app, $state, $producer, $worker);
    $token = 'alternate approval token';
    $runId = await $producer->startWorkflow('alternate.approval', $token, null);
    $run = await \Laravel\Workflow\WorkflowRuns::find($state, $runId);
    invariant(
        ($run['state'] ?? null) === 'queued',
        'Starting commits the run to its named store',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::find($app, $runId) is null,
        'Queue DB has no workflow state',
    );
    invariant(
        await split_store_queue_size($app, $lane) === 0,
        'Start leaves a durable state-side intent until relay',
    );
    invariant(
        await $worker->relayWorkflowDeliveries() === 1,
        'A separate worker publishes the start intent',
    );
    invariant(
        await split_store_queue_size($app, $lane) === 1,
        'The app database contains the physical job',
    );
    invariant(
        await split_store_queue_size($state, $lane) === 0,
        'The workflow state store contains no physical job',
    );

    $wrong = (new Hacklar\JobQueue($appWorker, null, null, null, $lane))
        ->withWorkflowStore($stateWorker, 'different');
    $wrong->workflowResult('alternate.approval', async ($_flow, $_input) ==> {
        invariant_violation(
            'A worker configured for a different store advanced the workflow',
        );
    });
    invariant(
        !await $wrong->workOne(),
        'A worker on the same lane ignores deliveries for a different store name',
    );
    invariant(
        await split_store_queue_size($app, $lane) === 1,
        'The wrong worker leaves the intended delivery claimable',
    );
    invariant(
        await $worker->workOne(),
        'The right worker advances the waiting run',
    );
    invariant(
        await $producer->waitingWorkflow($token) === $runId,
        'The producer finds the wait using a separate store connection',
    );

    $waiting = await \Laravel\Workflow\WorkflowRuns::show($state, $runId);
    invariant(
        ($waiting['state'] ?? null) === 'waiting' &&
            ($waiting['attributes'] ?? null) ===
                dict['database' => 'alternate'],
        'The step transaction and wait persist in the configured store',
    );
    $stateCheckpoints = await $state->execute(
        Hacklar\Sql::raw('SELECT id FROM lara_checkpoints'),
    );
    $appCheckpoints = await $app->execute(
        Hacklar\Sql::raw('SELECT id FROM lara_checkpoints'),
    );
    invariant(
        $stateCheckpoints['rows'] !== vec[] &&
            $appCheckpoints['rows'] === vec[],
        'Checkpoints only exist on the state connection',
    );

    assert_token_resume(
        await $producer->resumeWorkflow($token, 'approved'),
        \Laravel\Workflow\WorkflowResumeStatus::DUE,
        $runId,
    );
    await expect_job_failure<\Laravel\Workflow\PermanentStepFailure>($worker);
    $failed = await \Laravel\Workflow\WorkflowRuns::find($state, $runId);
    invariant(
        ($failed['state'] ?? null) === 'failed',
        'The failure settles the alternate-store run',
    );
    $fail->value = false;
    invariant(
        await $producer->retryWorkflow($runId),
        'Operator retry finds the failed run in its configured store',
    );
    await drain_split_workflow_queue($worker);
    $done = await \Laravel\Workflow\WorkflowRuns::show($state, $runId);
    invariant(
        ($done['output'] ?? null) === 'prepared|approved' &&
            $stepCalls->value === 1,
        'Retry reads the same stored value and keeps the committed step checkpoint',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::find($app, $runId) is null,
        'Retry never moves the workflow to the queue database',
    );

    await alternate_store_recovery($app, $state, $producer, $worker);
    await alternate_store_cancel_and_prune($state, $producer, $worker);
    if ($state->dialect() === Hacklar\Dialect::SQLITE) {
        await alternate_store_relay_after_ack_failure(
            $app,
            $state,
            $appWorker,
            $stateWorker,
        );
    }
}

async function alternate_store_rollback(
    \Illuminate\Database\Connection $app,
    \Illuminate\Database\Connection $state,
    Hacklar\JobQueue $producer,
    Hacklar\JobQueue $worker,
): Awaitable<void> {
    await $app->transaction(async $tx ==> {
        try {
            await $producer->startWorkflow(
                'alternate.wait',
                'wrong transaction',
                null,
                dict[],
                false,
                null,
                vec[],
                $tx,
            );
            invariant_violation(
                'The app transaction started a run in the separate store',
            );
        } catch (\HH\InvariantException $failure) {
            invariant(
                Str\contains(
                    $failure->getMessage(),
                    'configured workflow database',
                ),
                'The explicit transaction must belong to the workflow state connection',
            );
        }
    });
    $run = new Ref<?string>(null);
    $token = 'rolled-back alternate token';
    try {
        await $state->transaction(async $tx ==> {
            $run->value = await $producer->startWorkflow(
                'alternate.wait',
                $token,
                null,
                dict[],
                false,
                null,
                vec[$token],
                $tx,
            );
            throw new AlternateWorkflowRollback();
        });
    } catch (AlternateWorkflowRollback $_) {
    }
    $id = $run->value as nonnull;
    invariant(
        await \Laravel\Workflow\WorkflowRuns::find($state, $id) is null,
        'Rollback removes state in the alternate store',
    );
    assert_token_resume(
        await $producer->resumeWorkflow($token, 'rollback value'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    invariant(
        await $worker->relayWorkflowDeliveries() === 0,
        'Rollback also removes the cross-store delivery intent',
    );
}

async function drain_split_workflow_queue(
    Hacklar\JobQueue $worker,
): Awaitable<void> {
    for ($i = 0; $i < 8; $i++) {
        $worked = await $worker->workOne();
        if (!$worked) return;
    }
    invariant_violation('The split workflow queue did not settle');
}

async function alternate_store_recovery(
    \Illuminate\Database\Connection $app,
    \Illuminate\Database\Connection $state,
    Hacklar\JobQueue $producer,
    Hacklar\JobQueue $worker,
): Awaitable<void> {
    $token = 'alternate missing delivery';
    $run = await $producer->startWorkflow('alternate.wait', $token, null);
    invariant(
        await $worker->workOne(),
        'Start and suspend an alternate-store run',
    );
    await $worker->relayWorkflowDeliveries();
    $published = await split_store_queue_size($app, 'alternate-workflows');
    invariant(
        $published > 0,
        'Publish the waiting delivery before simulating its loss',
    );
    await $app->execute(
        Hacklar\Sql::raw('DELETE FROM lara_jobs WHERE queue_name = ')
            ->then(Hacklar\Sql::value('alternate-workflows')),
    );
    await $state->execute(
        Hacklar\Sql::raw(
            'UPDATE lara_workflow_runs SET resume_at = 0 WHERE id = ',
        )
            ->then(Hacklar\Sql::value($run)),
    );
    await $state->execute(
        Hacklar\Sql::raw(
            'UPDATE lara_workflow_inputs SET recover_at = 0 WHERE run_id = ',
        )
            ->then(Hacklar\Sql::value($run)),
    );
    invariant(
        await $worker->recoverWorkflows(1, 60) === 1,
        'Recovery scans the selected state store and notices an absent app delivery',
    );
    await $worker->relayWorkflowDeliveries();
    invariant(
        await split_store_queue_size($app, 'alternate-workflows') === 1,
        'Recovery publishes one replacement on the app queue',
    );
    assert_token_resume(
        await $producer->resumeWorkflow($token, 'recovered'),
        \Laravel\Workflow\WorkflowResumeStatus::DUE,
        $run,
    );
    await drain_split_workflow_queue($worker);
    $complete = await \Laravel\Workflow\WorkflowRuns::show($state, $run);
    invariant(
        ($complete['output'] ?? null) === 'recovered',
        'The recovered delivery completes on the original state store',
    );
}

async function alternate_store_cancel_and_prune(
    \Illuminate\Database\Connection $state,
    Hacklar\JobQueue $producer,
    Hacklar\JobQueue $worker,
): Awaitable<void> {
    $token = 'alternate cancelled token';
    $id = await $producer->startWorkflow(
        'alternate.wait',
        $token,
        null,
        dict[],
        false,
        null,
        vec[$token],
    );
    invariant(
        await $worker->relayWorkflowDeliveries() === 1,
        'Publish the run before cancelling it',
    );
    invariant(
        await $producer->cancelWorkflow($id, 'cancel alternate'),
        'Operator cancellation updates the alternate store',
    );
    assert_token_resume(
        await $producer->resumeWorkflow($token, 'too late'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    $run = await \Laravel\Workflow\WorkflowRuns::find($state, $id);
    invariant(
        ($run['state'] ?? null) === 'cancelled',
        'The stored run is cancelled',
    );
    invariant(
        await $worker->pruneWorkflows(\time()) === 3,
        'Pruning removes all completed and cancelled runs from the chosen store',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::find($state, $id) is null,
        'Prune removed the cancelled run',
    );
    await drain_split_workflow_queue($worker);
    invariant(
        await split_store_queue_size($state, 'alternate-workflows') === 0,
        'The state store never held worker deliveries',
    );
}

async function alternate_store_relay_after_ack_failure(
    \Illuminate\Database\Connection $app,
    \Illuminate\Database\Connection $state,
    \Illuminate\Database\Connection $appWorker,
    \Illuminate\Database\Connection $stateWorker,
): Awaitable<void> {
    $lane = 'relay-after-failure';
    $producer = (new Hacklar\JobQueue($app, null, null, null, $lane))
        ->withWorkflowStore($state, 'alternate');
    $worker = (new Hacklar\JobQueue($appWorker, null, null, null, $lane))
        ->withWorkflowStore($stateWorker, 'alternate');
    $calls = new Ref(0);
    foreach (vec[$producer, $worker] as $queue) {
        $queue->workflowResult('alternate.relay', async ($_flow, $input) ==> {
            $calls->value++;
            return $input;
        });
    }
    $id =
        await $producer->startWorkflow('alternate.relay', 'one delivery', null);
    // Fail only the source acknowledgment, after the independent app queue commits.
    await $state->execute(Hacklar\Sql::raw(
        "CREATE TRIGGER fixture_workflow_ack BEFORE DELETE ON lara_workflow_dispatches BEGIN SELECT RAISE(ABORT, 'fixture relay acknowledgment'); END",
    ));
    try {
        try {
            await $worker->relayWorkflowDeliveries();
            invariant_violation('Expected a source acknowledgment failure');
        } catch (\PDOException $error) {
            invariant(
                Str\contains(
                    $error->getMessage(),
                    'fixture relay acknowledgment',
                ),
                'Only the acknowledgment fails',
            );
        }
        invariant(
            await split_store_queue_size($app, $lane) === 1,
            'The app copy was committed before the source failed',
        );
    } finally {
        await $state->execute(
            Hacklar\Sql::raw('DROP TRIGGER fixture_workflow_ack'),
        );
    }
    await $worker->relayWorkflowDeliveries();
    invariant(
        await split_store_queue_size($app, $lane) === 1,
        'Replaying the same intent leaves a single physical delivery',
    );
    invariant(
        await $worker->relayWorkflowDeliveries() === 0,
        'Successful replay acknowledges the intent',
    );
    invariant(
        await $worker->workOne(),
        'The existing physical delivery advances normally',
    );
    invariant(!await $worker->workOne(), 'No second delivery survives repair');
    $done = await \Laravel\Workflow\WorkflowRuns::show($state, $id);
    invariant(
        ($done['output'] ?? null) === 'one delivery' && $calls->value === 1,
        'Replay does not run the workflow twice',
    );
}
