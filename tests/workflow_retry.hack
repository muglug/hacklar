namespace Hacklar\Test;

use type HH\Lib\Ref;
use namespace Hacklar;

<<__EntryPoint>>
async function verify_workflow_retry(): Awaitable<void> {
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    if ($mysql) $db = await \App\connect();
    else
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
            ':memory:',
        );
    try {
        if ($mysql) await temporary_workflow_tables($db);
        else
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                \App\migrations(),
            );
        await workflow_retry_contract($db);
        await workflow_wake_contract($db);
        if (!$mysql) await stale_wake_delivery_contract($db);
        await workflow_lifecycle_contract($db);
        await workflow_redelivery_after_lease_loss($db);
        await cancelled_workflow_inbox_contract($db);
        await workflow_recovery_respects_lease($db);
        echo
            "Workflow retry, step inspection, wake notifications and lifecycle events passed\n";
    } finally {
        await $db->close();
    }
}

async function cancelled_workflow_inbox_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $queue = new Hacklar\JobQueue($db, null, null, null, 'cancelled-inbox');
    $queue->workflowResult('buffered-inbox', async ($_flow, $input) ==> $input);
    $id = await $queue->startWorkflow('buffered-inbox', '', null);
    await (new \Laravel\Workflow\Workflow($db, $id, true))->inbox('messages')
        ->deliver('message', 'already buffered');
    $lease = (await \Laravel\Workflow\WorkflowLease::acquire($db, $id, 60))
        as nonnull;
    try {
        $handler =
            new \Laravel\Workflow\Workflow($db, $id, true, 0, null, $lease);
        invariant(
            await $queue->cancelWorkflow($id, 'operator stop'),
            'Cancel the run',
        );
        $key = \hash('sha256', $id."\0messages") as string;
        $buffered = await $db->execute(
            Hacklar\Sql::raw(
                'SELECT contents FROM lara_workflow_messages WHERE inbox_id = ',
            )
                ->then(Hacklar\Sql::value($key)),
        );
        invariant(
            ($buffered['rows'][0]['contents'] ?? null) === 'already buffered',
            'The inbox still contains its retained message',
        );
        try {
            await $handler->inbox('messages')->next();
            invariant_violation('A cancelled run returned a buffered message');
        } catch (\Laravel\Workflow\WorkflowCancelled $_) {
        }
    } finally {
        await $lease->release();
    }
}

async function workflow_recovery_respects_lease(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $queue =
        new Hacklar\JobQueue($db, null, null, null, 'active-lease-recovery');
    $queue->workflowResult(
        'leased-recovery',
        async ($_flow, $input) ==> $input,
    );
    $id =
        await $queue->startWorkflow('leased-recovery', 'retained input', null);
    $lease = (await \Laravel\Workflow\WorkflowLease::acquire($db, $id, 60))
        as nonnull;
    try {
        $input = await \Laravel\Workflow\WorkflowRuns::advanceInput(
            $db,
            $id,
            '',
            0,
            $id,
            $lease,
        );
        invariant($input is nonnull, 'Start the leased workflow');
        $match =
            Hacklar\Sql::raw(' WHERE id = ')->then(Hacklar\Sql::value($id));
        await $db->execute(
            Hacklar\Sql::raw('DELETE FROM lara_jobs')->then($match),
        );
        await $db->execute(
            Hacklar\Sql::raw('UPDATE lara_workflow_runs SET updated_at = ')
                ->then(Hacklar\Sql::value(\time() - 180))
                ->then($match),
        );
        await $db->execute(
            Hacklar\Sql::raw(
                'UPDATE lara_workflow_inputs SET recover_at = 0 WHERE run_id = ',
            )
                ->then(Hacklar\Sql::value($id)),
        );
        invariant(
            await $lease->owns($db),
            'The stale run still has a valid advance lease',
        );
        invariant(
            await $queue->recoverWorkflows(1, 60) === 0,
            'Recovery must not stage a delivery for a workflow that still owns its lease',
        );
        invariant(
            !await $queue->workOne(),
            'The worker has no recovery delivery to claim',
        );

        $abandoned = await $queue->startWorkflow(
            'leased-recovery',
            'missing delivery',
            null,
        );
        await $db->execute(
            Hacklar\Sql::raw('DELETE FROM lara_jobs WHERE id = ')
                ->then(Hacklar\Sql::value($abandoned)),
        );
        invariant(
            await $queue->recoverWorkflows(1, 60) === 1,
            'An earlier leased candidate does not consume the recovery limit',
        );
        invariant(
            await $queue->workOne(),
            'Recovery delivers the unleased run',
        );
        $restaged = await \Laravel\Workflow\WorkflowRuns::find($db, $abandoned);
        invariant(
            ($restaged['state'] ?? null) === 'completed',
            'The later candidate finishes before the leased candidate becomes eligible',
        );
    } finally {
        await $lease->release();
    }
    invariant(
        await $queue->recoverWorkflows(1, 60) === 1,
        'Releasing the lease makes the stale run recoverable',
    );
    invariant(await $queue->workOne(), 'Recovery delivers the run');
    $run = await \Laravel\Workflow\WorkflowRuns::find($db, $id);
    invariant(
        ($run['state'] ?? null) === 'completed',
        'The recovered run completes',
    );
}

async function workflow_redelivery_after_lease_loss(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $queue = new Hacklar\JobQueue($db, null, null, null, 'lease-recovery');
    $runs = new Ref(0);
    $outputs = new Ref<vec<?string>>(vec[]);
    $queue->workflowEvents()->completed()->listen(async $event ==> {
        $outputs->value[] = $event->output;
    });
    $queue->workflowResult('lease-loss', async ($flow, $_) ==> {
        $runs->value++;
        if ($runs->value === 1) {
            await $db->execute(
                Hacklar\Sql::raw('DELETE FROM cache_locks WHERE ')
                    ->then(Hacklar\Sql::identifier('key'))
                    ->then(Hacklar\Sql::raw(' = '))
                    ->then(Hacklar\Sql::value('workflow:'.$flow->id)),
            );
            return 'expired result';
        }
        return 'recovered result';
    });
    $id = await $queue->startWorkflow('lease-loss', '', null);
    invariant(
        await $queue->workOne(),
        'Worker receives the first physical delivery',
    );
    $state = await \Laravel\Workflow\WorkflowRuns::find($db, $id);
    invariant(
        ($state['state'] ?? null) === 'running' && $outputs->value === vec[],
        'An advance that lost ownership cannot publish completion',
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0 WHERE id = ')
            ->then(Hacklar\Sql::value($id)),
    );
    invariant(
        await $queue->workOne(),
        'The worker rescheduled the fenced execution',
    );
    invariant(
        $runs->value === 2 && $outputs->value === vec['recovered result'],
        'The successor lease publishes the only terminal result',
    );
}

async function temporary_workflow_tables(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    // The MySQL target can run against an existing database.
    $tables = vec[
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_runs (id CHAR(48) PRIMARY KEY, request_key CHAR(64) NOT NULL UNIQUE, name VARCHAR(160) NOT NULL, state VARCHAR(16) NOT NULL, resume_at BIGINT, last_error TEXT, updated_at BIGINT NOT NULL, retry_count INTEGER NOT NULL DEFAULT 0)',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_inputs (run_id CHAR(48) PRIMARY KEY, payload LONGTEXT, result LONGTEXT, recover_at BIGINT NOT NULL, purge_on_finish INTEGER NOT NULL, queue_route CHAR(64), active_delivery CHAR(48), run_context MEDIUMTEXT)',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_attributes (run_id CHAR(48) NOT NULL, label VARCHAR(80) NOT NULL, contents VARCHAR(255) NOT NULL, PRIMARY KEY (run_id,label))',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_messages (inbox_id CHAR(64) NOT NULL, position_no BIGINT NOT NULL, request_key CHAR(64) NOT NULL, contents TEXT, received_at BIGINT NOT NULL, PRIMARY KEY (inbox_id,position_no), UNIQUE (inbox_id,request_key))',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_tokens (token_id CHAR(64) PRIMARY KEY, run_id CHAR(48) NOT NULL, inbox_id CHAR(64) NOT NULL, INDEX lara_token_run (run_id))',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_starts (start_id CHAR(64) PRIMARY KEY, run_id CHAR(48) NOT NULL UNIQUE)',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_data (run_id CHAR(48) NOT NULL, kind VARCHAR(10) NOT NULL, data_key CHAR(64) NOT NULL, token_position BIGINT NOT NULL DEFAULT 0, PRIMARY KEY (run_id,kind,data_key))',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_checkpoints (id CHAR(64) PRIMARY KEY, result TEXT)',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_steps (run_id CHAR(48) NOT NULL, step_id CHAR(64) NOT NULL, name MEDIUMTEXT NOT NULL, kind VARCHAR(20) NOT NULL, generation INTEGER NOT NULL, attempts INTEGER NOT NULL, status VARCHAR(16) NOT NULL, started_at BIGINT NOT NULL, updated_at BIGINT NOT NULL, resume_at BIGINT, error MEDIUMTEXT, PRIMARY KEY (run_id,step_id))',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_signal_times (id CHAR(64) PRIMARY KEY, received_at BIGINT NOT NULL)',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_waits (run_id CHAR(48) NOT NULL, wait_key CHAR(64) NOT NULL, position_no BIGINT NOT NULL, kind VARCHAR(8) NOT NULL, name MEDIUMTEXT NOT NULL, deadline BIGINT, ready_at BIGINT, PRIMARY KEY (run_id,wait_key,position_no))',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_wake_deliveries (id CHAR(48) PRIMARY KEY, run_id CHAR(48) NOT NULL)',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_workflow_deliveries (id CHAR(48) PRIMARY KEY, run_id CHAR(48) NOT NULL, generation INTEGER NOT NULL, UNIQUE(run_id,generation))',
        ),
        Hacklar\Sql::raw(
            'CREATE TEMPORARY TABLE lara_jobs (id CHAR(48) PRIMARY KEY, name VARCHAR(160), payload MEDIUMTEXT, available BIGINT, attempts INT, failed_at BIGINT, queued_at BIGINT, reserved INTEGER NOT NULL DEFAULT 0, queue_name VARCHAR(100) NOT NULL)',
        ),
        Hacklar\Sql::raw('CREATE TEMPORARY TABLE cache_locks (')
            ->then(Hacklar\Sql::identifier('key'))
            ->then(Hacklar\Sql::raw(
                ' VARCHAR(255) NOT NULL PRIMARY KEY, owner VARCHAR(255) NOT NULL, expiration BIGINT NOT NULL)',
            )),
    ];
    foreach ($tables as $sql)
        await $db->execute($sql);
}

async function workflow_lifecycle_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $history = new Ref<vec<(string, string, int)>>(vec[]);
    $reentry = new Ref(0);
    $recovered = new Ref(false);
    $queue = new Hacklar\JobQueue($db, null, null, null, 'lifecycle');
    $events = $queue->workflowEvents();
    $events->completed()->listen(async $event ==> {
        $run = await \Laravel\Workflow\WorkflowRuns::find($db, $event->run->id);
        invariant(
            ($run['state'] ?? null) === 'completed' &&
                $event->output === "output\0bytes" &&
                $event->run->context->get('tenant') === 'original',
            'Completion listeners receive original context and committed output',
        );
        $history->value[] =
            tuple('completed', $event->run->id, $event->run->generation);
    });
    $events->failed()->listen(async $event ==> {
        $run = await \Laravel\Workflow\WorkflowRuns::find($db, $event->run->id);
        invariant(
            ($run['state'] ?? null) === 'failed' &&
                $event->run->context->getHidden('hidden') === 7 &&
                (
                    $event->error
                        is \Illuminate\Queue\ManuallyFailedException ||
                    $event->error
                        is \Illuminate\Queue\MaxAttemptsExceededException
                ),
            'Failure event follows durable failure and exposes the exception',
        );
        $history->value[] =
            tuple('failed', $event->run->id, $event->run->generation);
    });
    $events->cancelled()->listen(async $event ==> {
        $run = await \Laravel\Workflow\WorkflowRuns::show($db, $event->run->id);
        $purged = (
            await $db->execute(
                Hacklar\Sql::raw(
                    'SELECT run_context FROM lara_workflow_inputs WHERE run_id = ',
                )
                    ->then(Hacklar\Sql::value($event->run->id)),
            )
        )['rows'][0] ??
            null;
        invariant(
            ($run['state'] ?? null) === 'cancelled' &&
                ($run['purged'] ?? null) === true &&
                $event->reason === 'operator action' &&
                $event->run->context->getHidden('hidden') === 7 &&
                $purged is nonnull &&
                ($purged['run_context'] ?? null) is null,
            'Cancellation listeners receive context after the made-durable purge',
        );
        $history->value[] =
            tuple('cancelled', $event->run->id, $event->run->generation);
    });
    $queue->workflowResult(
        'observable',
        async ($flow, $payload) ==> {
            invariant(
                $payload === "input\0bytes" &&
                    $flow->context->get('tenant') === 'original' &&
                    $flow->context->getHidden('hidden') === 7,
                'Live definition restores original context before advancing',
            );
            $reentry->value++;
            if (!$recovered->value) {
                if ($reentry->value === 1)
                    throw new \DomainException('Transient');
                throw new \Illuminate\Queue\ManuallyFailedException(
                    'Do not retry this generation',
                );
            }
            return "output\0bytes";
        },
        async (\Laravel\Workflow\WorkflowFailed $event, string $input) ==> {
            invariant(
                $input === "input\0bytes" &&
                    $event->run->context->get('tenant') === 'original',
                'Failed hook sees retained input and origin context',
            );
            $history->value[] =
                tuple('hook', $event->run->id, $event->run->generation);
            throw new \RuntimeException(
                'Failed hook does not suppress the event',
            );
        },
    );
    $context = new \Illuminate\Log\Context\Repository();
    $context->set('tenant', 'original');
    $context->set('hidden', 7, true);
    $failed = await $queue->startWorkflow(
        'observable',
        "input\0bytes",
        null,
        dict[],
        false,
        $context,
    );
    $context->set('tenant', 'changed');
    await expect_job_failure<\DomainException>($queue);
    invariant(
        $history->value === vec[],
        'Transient failure emits no terminal event',
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0 WHERE id = ')
            ->then(Hacklar\Sql::value($failed)),
    );
    await expect_job_failure<\Illuminate\Queue\ManuallyFailedException>($queue);
    invariant(
        $history->value ===
            vec[tuple('hook', $failed, 0), tuple('failed', $failed, 0)],
        'Failed runs emit once after their configured failure hook',
    );
    $recovered->value = true;
    invariant(
        await $queue->retryWorkflow($failed),
        'Retry the failed generation',
    );
    invariant(await $queue->workOne(), 'Retry commits completion');
    $context->set('tenant', 'original');
    $cancelled = await $queue->startWorkflow(
        'observable',
        "input\0bytes",
        null,
        dict[],
        true,
        $context,
    );
    invariant(
        await $queue->cancelWorkflow($cancelled, 'operator action'),
        'Cancel a queued run',
    );
    invariant(
        !await $queue->cancelWorkflow($cancelled, 'duplicate'),
        'Do not emit duplicate cancellation',
    );
    invariant(await $queue->workOne(), 'The cancelled delivery is retired');
    invariant(!await $queue->workOne(), 'No successor for cancelled delivery');
    invariant(
        $history->value ===
            vec[
                tuple('hook', $failed, 0),
                tuple('failed', $failed, 0),
                tuple('completed', $failed, 1),
                tuple('cancelled', $cancelled, 0),
            ] &&
            $reentry->value === 3,
        'Only the winning transitions emit lifecycle events across replay and retry',
    );
}

async function workflow_retry_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $run = await \Laravel\Workflow\WorkflowRuns::create(
        $db,
        \Illuminate\Support\Str::uuid(),
        'refund',
        null,
        false,
    );
    await \Laravel\Workflow\WorkflowRuns::keepInput(
        $db,
        $run,
        "stored\0input",
        0,
        false,
        'isolated-route',
    );
    $workflow = new \Laravel\Workflow\Workflow($db, $run, true, 0);
    $calls = new Ref(0);
    $once = async (Hacklar\Transaction $_) ==> {
        $calls->value++;
        return 'receipt';
    };
    invariant(
        await $workflow->step('receipt', $once) === 'receipt',
        'Save completed SQL checkpoint',
    );
    $observed = new Ref<vec<(string, int)>>(vec[]);
    $broken = new Ref(true);
    $charge = async (
        Hacklar\Transaction $_,
        \Laravel\Workflow\StepAttempt $attempt,
    ) ==> {
        $observed->value[] = tuple($attempt['key'], $attempt['attempt']);
        if ($broken->value || $attempt['attempt'] === 1)
            throw new \DomainException('Refund provider rejected the request');
        return 'done';
    };
    try {
        await $workflow->retryStep('refund', $charge, 2, vec[0]);
        invariant_violation('Expected failure after attempts run out');
    } catch (\Laravel\Workflow\PermanentStepFailure $_) {
    }
    invariant(
        await \Laravel\Workflow\WorkflowRuns::finish(
            $db,
            $run,
            'failed',
            null,
            'provider error',
            0,
        ),
        'Finish failed run',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::advance($db, $run, '', 0) is null,
        'Ignore stale delivery until operator retries',
    );
    invariant(
        !await \Laravel\Workflow\WorkflowRuns::update($db, $run, 'cancelled'),
        'An ordinary state update cannot reopen a terminal failure',
    );

    $show = await \Laravel\Workflow\WorkflowRuns::show($db, $run);
    $steps = ($show['steps'] ?? null) as vec<_>;
    $indexed = dict[];
    foreach ($steps as $step) {
        $fields = $step as dict<_, _>;
        $indexed[($fields['name'] ?? null) as string] = $fields;
    }
    invariant(
        ($indexed['receipt']['status'] ?? null) === 'completed' &&
            ($indexed['refund']['status'] ?? null) === 'failed' &&
            ($indexed['refund']['attempts'] ?? null) === 2 &&
            ($indexed['refund']['error'] ?? null) ===
                'Refund provider rejected the request',
        'Inspect completed and failed steps with attempt counts',
    );

    try {
        await $db->transaction(
            async $tx ==> {
                $wrong = await \Laravel\Workflow\WorkflowRuns::prepareRetry(
                    $tx,
                    $run,
                    'other-route',
                    false,
                );
                invariant(
                    $wrong is null,
                    'Retry belongs to its original queue',
                );
                invariant(
                    await \Laravel\Workflow\WorkflowRuns::prepareRetry(
                        $tx,
                        $run,
                        'isolated-route',
                        false,
                    ) ===
                        'refund',
                    'Prepare operator retry',
                );
                throw new \DomainException('Wake-up staging rolled back');
            },
            1,
            $db->dialect() === Hacklar\Dialect::SQLITE,
        );
    } catch (\DomainException $_) {
    }
    $rolled_back = await \Laravel\Workflow\WorkflowRuns::find($db, $run);
    invariant(
        ($rolled_back['state'] ?? null) === 'failed',
        'Rollback preserves failed state',
    );

    $retry = () ==> $db->transaction(
        $tx ==> \Laravel\Workflow\WorkflowRuns::prepareRetry(
            $tx,
            $run,
            'isolated-route',
            false,
        ),
        1,
        $db->dialect() === Hacklar\Dialect::SQLITE,
    );
    concurrent {
        $first = await $retry();
        $second = await $retry();
    }
    invariant(
        ($first === 'refund' && $second is null) ||
            ($first is null && $second === 'refund'),
        'Only one operator can prepare the retry',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::advance(
            $db,
            $run,
            'wrong input',
            1,
        ) ===
            "stored\0input",
        'Retry uses the retained input',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::advance($db, $run, '', 0) is null,
        'The old delivery cannot start the newer generation',
    );
    invariant(
        !await \Laravel\Workflow\WorkflowRuns::finish(
            $db,
            $run,
            'completed',
            'stale output',
            null,
            0,
        ),
        'The old delivery cannot finish the newer generation',
    );
    invariant(
        !await \Laravel\Workflow\WorkflowRuns::update(
            $db,
            $run,
            'waiting',
            0,
            null,
            0,
        ),
        'The old delivery cannot change the newer generation state',
    );
    try {
        await $workflow->step('stale', $once);
        invariant_violation('The old delivery cannot write checkpoints');
    } catch (\Laravel\Workflow\WorkflowCancelled $_) {
    }
    try {
        await $workflow->inbox('pending')->nextWithin(0);
        invariant_violation('The old delivery cannot write inbox checkpoints');
    } catch (\Laravel\Workflow\WorkflowCancelled $_) {
    }
    $workflow = new \Laravel\Workflow\Workflow($db, $run, true, 1);
    invariant(
        await $workflow->step('receipt', $once) === 'receipt' &&
            $calls->value === 1,
        'Succeeded step never runs twice',
    );
    $broken->value = false;
    invariant(
        await $workflow->retryStep('refund', $charge, 2, vec[0]) === 'done',
        'Operator retry restarts the failed step budget',
    );
    $key = $observed->value[0][0];
    invariant(
        $observed->value ===
            vec[tuple($key, 1), tuple($key, 2), tuple($key, 1), tuple($key, 2)],
        'Reuse external idempotency key and reset attempt numbers',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::finish(
            $db,
            $run,
            'completed',
            'done',
        ),
        'Complete recovered run',
    );
    invariant(await $retry() is null, 'Completed run is terminal');

    $legacy = await \Laravel\Workflow\WorkflowRuns::create(
        $db,
        \Illuminate\Support\Str::uuid(),
        'legacy',
        null,
        false,
    );
    await \Laravel\Workflow\WorkflowRuns::keepInput(
        $db,
        $legacy,
        'legacy input',
        0,
        false,
        'isolated-route',
    );
    // A pre-metadata run only had opaque checkpoint keys.
    foreach (
        dict['success' => 'ok:existing', 'failure' => 'failed:old failure'] as
            $step => $outcome
    ) {
        $data = \hash('sha256', $legacy."\0attempt:1\0".$step) as string;
        await Hacklar\Writes::insert(
            $db,
            'lara_checkpoints',
            vec[dict['id' => $data, 'result' => $outcome]],
        );
        await \Laravel\Workflow\WorkflowRuns::owns(
            $db,
            $legacy,
            'checkpoint',
            $data,
        );
    }
    invariant(
        await \Laravel\Workflow\WorkflowRuns::finish($db, $legacy, 'failed'),
        'Legacy run failed',
    );
    $prepared = await $db->transaction(
        $tx ==> \Laravel\Workflow\WorkflowRuns::prepareRetry(
            $tx,
            $legacy,
            'isolated-route',
            false,
        ),
        1,
        $db->dialect() === Hacklar\Dialect::SQLITE,
    );
    invariant($prepared === 'legacy', 'Retry legacy run with retained input');
    $legacy_inbox = new \Laravel\Workflow\WorkflowInbox($db, $legacy, 'legacy');
    try {
        await $legacy_inbox->next();
        invariant_violation('Expected an empty legacy inbox to suspend');
    } catch (\Laravel\Workflow\WorkflowSuspended $_) {
    }
    $legacy_workflow = new \Laravel\Workflow\Workflow($db, $legacy, true);
    $old = await $legacy_workflow->retryStep(
        'success',
        async ($_tx, $_attempt) ==> 'unexpected',
        1,
    );
    $new = await $legacy_workflow->retryStep(
        'failure',
        async ($_tx, $_attempt) ==> 'new',
        1,
    );
    invariant(
        $old === 'existing' && $new === 'new',
        'Import legacy success while replacing legacy failure after explicit retry',
    );

    $purged = await \Laravel\Workflow\WorkflowRuns::create(
        $db,
        \Illuminate\Support\Str::uuid(),
        'purged',
        null,
        false,
    );
    await \Laravel\Workflow\WorkflowRuns::keepInput(
        $db,
        $purged,
        'sensitive input',
        0,
        true,
        'isolated-route',
    );
    await (new \Laravel\Workflow\Workflow($db, $purged, true))->step(
        'private action',
        async $_ ==> 'sensitive checkpoint',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::finish($db, $purged, 'failed'),
        'Finish purged run',
    );
    $record = await \Laravel\Workflow\WorkflowRuns::show($db, $purged);
    invariant(
        ($record['steps'] ?? null) === vec[] &&
            ($record['purged'] ?? null) === true,
        'Purge removes step inspection data',
    );
    $unavailable = await $db->transaction(
        $tx ==> \Laravel\Workflow\WorkflowRuns::prepareRetry(
            $tx,
            $purged,
            'isolated-route',
            false,
        ),
        1,
        $db->dialect() === Hacklar\Dialect::SQLITE,
    );
    invariant($unavailable is null, 'A purged input cannot restart');
}

async function workflow_wake_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $route = 'signal-queue';
    $id = await \Laravel\Workflow\WorkflowRuns::create(
        $db,
        \Illuminate\Support\Str::uuid(),
        'review',
        null,
        false,
    );
    await \Laravel\Workflow\WorkflowRuns::keepInput(
        $db,
        $id,
        'case',
        0,
        false,
        $route,
    );
    $workflow = new \Laravel\Workflow\Workflow($db, $id, true);
    $inbox = $workflow->inbox('reviewers');
    // Each replay begins with the first item, and this run has consumed one.
    await $inbox->deliver('reviewer-1', 'seen');
    invariant(await $inbox->next() === 'seen', 'First inbox value');
    $custom =
        await $workflow->timedRead('custom', 0, async ($_tx, $_until) ==> null);
    invariant(
        $custom is null,
        'Custom timed reads can omit a notification target',
    );
    $later = \time() + 120;
    try {
        await $workflow->parallel(
            dict[
                'decision' => () ==> $workflow->waitFor('decision'),
                'inbox' => () ==> $inbox->next(),
            ],
            2,
        );
        invariant_violation('Expected both parallel reads to suspend');
    } catch (\Laravel\Workflow\WorkflowSuspended $wait) {
        invariant(
            \HH\Lib\C\count($wait->waits) === 2,
            'Parallel suspension keeps every wait target',
        );
        invariant(
            await \Laravel\Workflow\WorkflowRuns::suspend(
                $db,
                $id,
                new \Laravel\Workflow\WorkflowSuspended($later, $wait->waits),
                0,
            ) ===
                $later,
            'Arm a future wake with no early delivery',
        );
    }
    $details = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
    $waits = ($details['waits'] ?? null) as vec<_>;
    invariant(
        \HH\Lib\C\count($waits) === 2,
        'Report the active signal and inbox wait',
    );
    await $workflow->signal('unrelated', 'early');
    await $inbox->deliver('reviewer-1', 'seen');
    invariant(
        await \Laravel\Workflow\WorkflowRuns::wakeCandidates(
            $db,
            $route,
            false,
            10,
        ) ===
            vec[],
        'Other signals and duplicate inbox messages do not wake the run',
    );
    await $inbox->deliver('reviewer-2', 'arrived');
    await $workflow->signal('decision', 'approved');
    invariant(
        await \Laravel\Workflow\WorkflowRuns::wakeCandidates(
            $db,
            'another-queue',
            false,
            10,
        ) ===
            vec[],
        'Only the matching queue sees the wait',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::wakeCandidates(
            $db,
            $route,
            false,
            10,
        ) ===
            vec[$id],
        'Multiple eligible waits share one run wake',
    );
    $delivery = 'wake-delivery';
    $take = () ==> $db->transaction(
        async $tx ==> {
            $wake = await \Laravel\Workflow\WorkflowRuns::takeWake(
                $tx,
                $id,
                $route,
                false,
            );
            if ($wake is nonnull)
                await \Laravel\Workflow\WorkflowRuns::setWakeDelivery(
                    $tx,
                    $id,
                    $delivery,
                );
            return $wake;
        },
        1,
        $db->dialect() === Hacklar\Dialect::SQLITE,
    );
    try {
        await $db->transaction(
            async $tx ==> {
                invariant(
                    await \Laravel\Workflow\WorkflowRuns::takeWake(
                        $tx,
                        $id,
                        $route,
                        false,
                    ) is nonnull,
                    'Claim notification under lock',
                );
                throw new \DomainException('Could not stage wake');
            },
            1,
            $db->dialect() === Hacklar\Dialect::SQLITE,
        );
    } catch (\DomainException $_) {
    }
    $candidate = await $take();
    invariant(
        $candidate === shape('name' => 'review', 'generation' => 0),
        'Rollback returns an unconsumed wake to the queue',
    );
    invariant(
        await $take() is null,
        'Same notifications cannot schedule multiple wakes',
    );
    $updated = await \Laravel\Workflow\WorkflowRuns::find($db, $id);
    invariant(
        Hacklar\Value::integer($updated['resume_at'] ?? null) < $later,
        'Claiming a notification advances the run immediately',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::activeWake($db, $id) ===
            $delivery,
        'Wake staging records the active physical delivery',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::advance($db, $id, '', 0, $id)
            is null,
        'The older physical delivery cannot advance the run',
    );
    invariant(
        !await \Laravel\Workflow\WorkflowRuns::finish(
            $db,
            $id,
            'failed',
            null,
            'obsolete failure',
            0,
            $id,
        ),
        'An exhausted older delivery cannot terminate the run',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::advance(
            $db,
            $id,
            '',
            0,
            $delivery,
        ) ===
            'case',
        'Wake delivery advances with the retained input',
    );
    invariant(
        await $workflow->waitFor('decision') === 'approved',
        'Early wake retains the received signal',
    );
    invariant(
        await $inbox->next() === 'arrived',
        'Early wake retains the inbox order',
    );

    try {
        await $workflow->waitFor('between-read-and-suspend');
        invariant_violation('Expected unregistered signal to wait');
    } catch (\Laravel\Workflow\WorkflowSuspended $wait) {
        await $workflow->signal('between-read-and-suspend', 'received');
        $armed = await \Laravel\Workflow\WorkflowRuns::suspend(
            $db,
            $id,
            new \Laravel\Workflow\WorkflowSuspended($later, $wait->waits),
            0,
        );
        invariant(
            $armed is nonnull && $armed < $later,
            'Registration notices a delivery that won the race',
        );
    }
    invariant(
        await \Laravel\Workflow\WorkflowRuns::wakeCandidates(
            $db,
            $route,
            false,
            10,
        ) ===
            vec[],
        'Registering an already received signal asks for no duplicate wake',
    );
    invariant(
        await \Laravel\Workflow\WorkflowRuns::finish(
            $db,
            $id,
            'completed',
            'done',
            null,
            0,
            $delivery,
        ),
        'Finish notified run',
    );
    $details = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
    invariant(
        ($details['waits'] ?? null) === vec[],
        'Terminal run has no pending waits',
    );
}

async function stale_wake_delivery_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $queue = new Hacklar\JobQueue($db);
    $entries = new Ref(0);
    $queue->workflow('multiple-reads', async ($flow, $_) ==> {
        $entries->value++;
        await $flow->waitFor('first');
        await $flow->waitFor('second');
        await $flow->waitFor('third');
    });
    $id = await $queue->startWorkflow('multiple-reads', '', null);
    $flow = new \Laravel\Workflow\Workflow($db, $id, true);
    invariant(await $queue->workOne(), 'First signal wait');
    await $flow->signal('first', 'one');
    invariant(
        await $queue->workOne(),
        'First fresh wake enters the second wait',
    );
    $first = await \Laravel\Workflow\WorkflowRuns::activeWake($db, $id);
    invariant($first is nonnull, 'First wake delivery');
    $rows = await $db->execute(
        Hacklar\Sql::raw('SELECT name, payload FROM lara_jobs WHERE id = ')
            ->then(Hacklar\Sql::value($first)),
    );
    $previous = $rows['rows'][0] ?? null;
    invariant($previous is nonnull, 'First wake queued a continuation');
    await $flow->signal('second', 'two');
    invariant(
        await $queue->workOne(),
        'Second fresh wake enters the third wait',
    );
    $second = await \Laravel\Workflow\WorkflowRuns::activeWake($db, $id);
    invariant(
        $second is nonnull && $first !== $second && $entries->value === 3,
        'New wake replaced the prior delivery',
    );
    $count = await Hacklar\Writes::insert($db, 'lara_jobs', vec[dict[
        'id' => $first,
        'name' => ($previous['name'] ?? null) as string,
        'payload' => ($previous['payload'] ?? null) as string,
        'available' => 0,
        'attempts' => 0,
    ]]);
    invariant($count === 1, 'Simulate redelivery of the newly obsolete wake');
    invariant(
        await $queue->workOne(),
        'The worker acknowledges the obsolete wake',
    );
    invariant(
        $entries->value === 3,
        'The obsolete wake never re-enters the workflow',
    );
    $run = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
    $waits = ($run['waits'] ?? null) as vec<_>;
    $wait = ($waits[0] ?? null) as dict<_, _>;
    invariant(
        ($run['state'] ?? null) === 'waiting' &&
            ($wait['name'] ?? null) === 'third',
        'The active wait survives stale redelivery',
    );
    await $flow->signal('third', 'three');
    invariant(await $queue->workOne(), 'The third signal wakes the workflow');
    $run = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
    invariant(
        ($run['state'] ?? null) === 'completed' && $entries->value === 4,
        'The active delivery completes the workflow once',
    );
}
