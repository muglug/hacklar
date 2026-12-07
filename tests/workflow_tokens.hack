namespace Hacklar\Test;

use namespace HH\Lib\{File, Str, Vec};
use namespace Hacklar;
use type HH\Lib\Ref;

final class WorkflowTokenTransactionRollback extends \RuntimeException {}

<<__EntryPoint>>
async function verify_workflow_tokens(): Awaitable<void> {
    using $file = File\temporary_file('larahack-workflow-tokens-');
    $path = $file->getHandle()->getPath();
    $db = await \App\connect(null, $path);
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        $queue = new Hacklar\JobQueue($db, null, null, null, 'token-workflows');
        $queue->workflowResult('token.once', async ($flow, $token) ==> {
            return await $flow->waitForToken($token);
        });
        await transactional_workflow_token_claims($db, $queue);
        await workflow_token_ownership($db, $queue);
        await ordered_workflow_token_inbox($db, $queue);
        await workflow_token_deadline($db, $queue);
        await retry_retains_workflow_token_values($db, $queue);
        $peer = await \App\connect(null, $path);
        try {
            await concurrent_workflow_token_deliveries($db, $queue, $peer);
            await concurrent_first_token_deliveries($db, $queue, $peer);
            await active_workflow_start_keys($db, $queue, $peer);
        } finally {
            await $peer->close();
        }
        echo
            "Durable workflow tokens, parallel resumes, and active starts passed\n";
    } finally {
        await $db->close();
    }
}

function assert_token_resume(
    \Laravel\Workflow\WorkflowTokenResume $actual,
    \Laravel\Workflow\WorkflowResumeStatus $status,
    ?string $run,
): void {
    invariant(
        $actual['status'] === $status && $actual['run_id'] === $run,
        'Expected resume %s for %s, got %s for %s',
        $status,
        $run ?? '(no run)',
        $actual['status'],
        $actual['run_id'] ?? '(no run)',
    );
}

async function transactional_workflow_token_claims(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
): Awaitable<void> {
    $token = 'rollback approval';
    $run = new Ref<?string>(null);
    try {
        await $db->transaction(async $tx ==> {
            $id = await $queue->startWorkflow(
                'token.once',
                $token,
                null,
                dict[],
                false,
                null,
                vec[$token],
                $tx,
            );
            $run->value = $id;
            assert_token_resume(
                await $queue->resumeWorkflow(
                    $token,
                    'transactional value',
                    'tx-message',
                    $id,
                    $tx,
                ),
                \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
                $id,
            );
            throw new WorkflowTokenTransactionRollback();
        });
    } catch (WorkflowTokenTransactionRollback $_) {
    }
    $rolledBack = $run->value as nonnull;
    invariant(
        await \Laravel\Workflow\WorkflowRuns::find($db, $rolledBack) is null,
        'A rolled-back start leaves no run',
    );
    $inbox = \Laravel\Workflow\WorkflowTokens::key($rolledBack, $token);
    $messages = await $db->execute(
        Hacklar\Sql::raw(
            'SELECT contents FROM lara_workflow_messages WHERE inbox_id = ',
        )
            ->then(Hacklar\Sql::value($inbox)),
    );
    invariant(
        $messages['rows'] === vec[],
        'Rollback also removes the value buffered in the same transaction',
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'stale'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    invariant(
        !await $queue->workOne(),
        'A rolled-back start leaves no queue delivery',
    );
}

async function workflow_token_ownership(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
): Awaitable<void> {
    $token = 'expenses.42.approval';
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'before claim'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    $first = await $queue->startWorkflow('token.once', $token, null);
    invariant(
        await $queue->workOne(),
        'The first run claims ownership by waiting',
    );
    invariant(
        await $queue->waitingWorkflow($token) === $first,
        'Find the suspended token owner',
    );

    $free = 'candidate secondary token';
    await $db->transaction(async $tx ==> {
        try {
            await $queue->startWorkflow(
                'token.once',
                $token,
                null,
                dict[],
                false,
                null,
                vec[$free, $token],
                $tx,
            );
            invariant_violation('A second active run claimed an owned token');
        } catch (\Laravel\Workflow\WorkflowTokenOwned $error) {
            invariant(
                $error->ownerId === $first,
                'The conflict identifies the existing owner',
            );
        }
    });
    assert_token_resume(
        await $queue->resumeWorkflow($free, 'not partially claimed'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    invariant(
        !await $queue->workOne(),
        'A caught ownership conflict leaves no candidate delivery',
    );
    $rival = await $queue->startWorkflow('token.once', $token, null);
    await expect_job_failure<\Laravel\Workflow\PermanentStepFailure>($queue);
    $rivalState = await \Laravel\Workflow\WorkflowRuns::find($db, $rival);
    $owner = await $queue->waitingWorkflow($token);
    invariant(
        ($rivalState['state'] ?? null) === 'failed' && $owner === $first,
        'A second waiter fails without displacing the unfinished owner',
    );
    invariant(
        await $queue->cancelWorkflow($first, 'closed'),
        'Cancellation ends the first run',
    );
    invariant(
        await $queue->waitingWorkflow($token) is null,
        'A cancelled owner is no longer waiting',
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'after cancellation'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    await $db->execute(
        Hacklar\Sql::raw('UPDATE lara_jobs SET available = 0 WHERE id = ')
            ->then(Hacklar\Sql::value($first)),
    );
    await $queue->workOne();

    $second = await $queue->startWorkflow(
        'token.once',
        $token,
        null,
        dict[],
        false,
        null,
        vec[$token],
    );
    invariant(
        await $queue->waitingWorkflow($token) is null,
        'An early claim is not an active wait',
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'old owner', null, $first),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'new decision', null, $second),
        \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
        $second,
    );
    invariant(
        await $queue->workOne(),
        'The new owner consumes its early value',
    );
    $completed = await \Laravel\Workflow\WorkflowRuns::show($db, $second);
    invariant(
        ($completed['output'] ?? null) === 'new decision',
        'Unowned deliveries and deliveries for the old owner never reach the new run',
    );
    invariant(
        await $queue->waitingWorkflow($token) is null,
        'Completion clears the wait',
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'after completion'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
}

async function ordered_workflow_token_inbox(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
): Awaitable<void> {
    $queue->workflowResult('token.inbox', async ($flow, $token) ==> {
        $inbox = $flow->tokenInbox($token);
        $parts = vec[];
        for ($index = 0; $index < 3; $index++)
            $parts[] = await $inbox->next();
        return Str\join($parts, '|');
    });
    $token = 'ordered receipts';
    $run = await $queue->startWorkflow('token.inbox', $token, null);
    invariant(
        await $queue->workOne(),
        'The inbox suspends for its first value',
    );
    invariant(
        await $queue->waitingWorkflow($token) === $run,
        'A suspended inbox has a token owner',
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'first', 'delivery-1'),
        \Laravel\Workflow\WorkflowResumeStatus::DUE,
        $run,
    );
    $duplicate = await $queue->resumeWorkflow($token, 'first', 'delivery-1');
    invariant(
        $duplicate['run_id'] === $run,
        'An idempotent repeat resolves to the original owner',
    );
    try {
        await $queue->resumeWorkflow($token, 'changed value', 'delivery-1');
        invariant_violation('Reused delivery key changed the value');
    } catch (\HH\InvariantException $failure) {
        invariant(
            Str\contains($failure->getMessage(), 'different contents'),
            'A delivery key cannot overwrite its original value',
        );
    }
    invariant(
        await $queue->workOne(),
        'First receipt wakes the inbox immediately',
    );
    invariant(
        await $queue->waitingWorkflow($token) === $run,
        'Replay waits for a new value, even after the request repeats',
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'second'),
        \Laravel\Workflow\WorkflowResumeStatus::DUE,
        $run,
    );
    $repeat = await $queue->resumeWorkflow($token, 'second');
    invariant(
        $repeat['run_id'] === $run,
        'A delivery without a request key appends even when its value repeats',
    );
    invariant(await $queue->workOne(), 'Read both separately delivered values');
    $read = await \Laravel\Workflow\WorkflowRuns::show($db, $run);
    invariant(
        ($read['output'] ?? null) === 'first|second|second',
        'Values replay in arrival order with deduplication only for explicit request keys',
    );
    invariant(
        !await $queue->workOne(),
        'Repeated delivery creates no duplicate active wake',
    );
}

async function workflow_token_deadline(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
): Awaitable<void> {
    $queue->workflowResult('token.deadline', async ($flow, $name) ==> {
        $immediate =
            await $flow->waitForTokenWithin($flow->resumeToken('zero'), 0);
        invariant(
            $immediate is null,
            'An unfulfilled zero-duration wait times out',
        );
        $inbox = $flow->tokenInbox($flow->resumeToken($name));
        $decision = await $inbox->nextWithin(2);
        $late = await $inbox->next();
        return ($decision ?? 'timed out').'|'.$late;
    });
    $name = 'deadline receipts';
    $run = await $queue->startWorkflow('token.deadline', $name, null);
    $token =
        (new \Laravel\Workflow\Workflow($db, $run, true))->resumeToken($name);
    invariant(await $queue->workOne(), 'The named inbox records a deadline');
    invariant(
        await $queue->waitingWorkflow($token) === $run,
        'The timed read waits on the token',
    );
    $record = await \Laravel\Workflow\WorkflowRuns::find($db, $run);
    $deadline = Hacklar\Value::integer($record['resume_at'] ?? null);
    $delay = $deadline - \time() + 1;
    if ($delay > 0) await \HH\Asio\usleep(1000000 * $delay);
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'late value'),
        \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
        $run,
    );
    invariant(
        await $queue->workOne(),
        'Replaying the expired wait evaluates its deadline',
    );
    $completed = await \Laravel\Workflow\WorkflowRuns::show($db, $run);
    invariant(
        ($completed['output'] ?? null) === 'timed out|late value',
        'A late value cannot satisfy the expired read and remains available at the same inbox position',
    );
}

async function retry_retains_workflow_token_values(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
): Awaitable<void> {
    $fail = new Ref(true);
    $queue->workflowResult('token.retry', async ($flow, $token) ==> {
        if ($fail->value)
            throw new \Laravel\Workflow\PermanentStepFailure(
                'Retry named token run',
            );
        return await $flow->waitForToken($token);
    });
    $token = 'retry receipt';
    $retained = "original\x00\xffvalue";
    $failed = await $queue->startWorkflow(
        'token.retry',
        $token,
        null,
        dict[],
        false,
        null,
        vec[$token],
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, $retained, 'same-key'),
        \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
        $failed,
    );
    await expect_job_failure<\Laravel\Workflow\PermanentStepFailure>($queue);
    $state = await \Laravel\Workflow\WorkflowRuns::find($db, $failed);
    invariant(
        ($state['state'] ?? null) === 'failed',
        'The owner fails before reaching its wait',
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'nobody'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    $other = await $queue->startWorkflow(
        'token.once',
        $token,
        null,
        dict[],
        false,
        null,
        vec[$token],
    );
    assert_token_resume(
        await $queue->resumeWorkflow($token, 'another owner', 'same-key'),
        \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
        $other,
    );
    invariant(
        await $queue->workOne(),
        'Another owner gets its own value while the first run is failed',
    );
    $otherRun = await \Laravel\Workflow\WorkflowRuns::show($db, $other);
    invariant(
        ($otherRun['output'] ?? null) === 'another owner',
        'Values and request keys are scoped to an owner',
    );
    $fail->value = false;
    invariant(
        await $queue->retryWorkflow($failed),
        'Retry the originally failed owner',
    );
    invariant(
        await $queue->workOne(),
        'The retry reclaims the token and reads its retained value',
    );
    $retried = await \Laravel\Workflow\WorkflowRuns::show($db, $failed);
    invariant(
        ($retried['output_base64'] ?? null) === \base64_encode($retained),
        'Operator retry does not lose an early value from the original run',
    );
}

async function concurrent_workflow_token_deliveries(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
    \Illuminate\Database\Connection $peer,
): Awaitable<void> {
    $other = new Hacklar\JobQueue($peer, null, null, null, 'token-workflows');
    $queue->workflowResult('token.parallel', async ($flow, $token) ==> {
        $inbox = $flow->tokenInbox($token);
        $values = vec[];
        for ($index = 0; $index < 9; $index++)
            $values[] = await $inbox->next();
        return Str\join(Vec\sort($values), ',');
    });
    $token = 'concurrent receipts';
    $run = await $queue->startWorkflow('token.parallel', $token, null);
    invariant(
        await $queue->workOne(),
        'The owner waits before concurrent sends',
    );
    $deliveries = await Vec\map_async(
        Vec\range(0, 9),
        async $index ==> {
            $sender = $index % 2 === 0 ? $queue : $other;
            $value = (string)($index >= 8 ? 8 : $index);
            return await $sender->resumeWorkflow(
                $token,
                $value,
                'parallel-'.$value,
            );
        },
    );
    foreach ($deliveries as $status) {
        invariant(
            $status['run_id'] === $run,
            'Every racing delivery resolves to the same owner',
        );
    }
    invariant(
        await $queue->workOne(),
        'The batched wake reads every accepted value',
    );
    $completed = await \Laravel\Workflow\WorkflowRuns::show($db, $run);
    invariant(
        ($completed['output'] ?? null) === '0,1,2,3,4,5,6,7,8',
        'Parallel sends preserve every value and dedupe the racing request key',
    );
    invariant(
        !await $queue->workOne(),
        'Only one active wake is needed for the concurrent batch',
    );
}

async function concurrent_first_token_deliveries(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
    \Illuminate\Database\Connection $peer,
): Awaitable<void> {
    $other = new Hacklar\JobQueue($peer, null, null, null, 'token-workflows');
    for ($round = 0; $round < 24; $round++) {
        $leftToken = 'first left token '.$round;
        $rightToken = 'first right token '.$round;
        $leftValue = 'left value '.$round;
        $rightValue = 'right value '.$round;
        $receipt = $round % 2 === 0 ? 'first receipt '.$round : null;
        $left = await $queue->startWorkflow(
            'token.once',
            $leftToken,
            null,
            dict[],
            false,
            null,
            vec[$leftToken],
        );
        $right = await $queue->startWorkflow(
            'token.once',
            $rightToken,
            null,
            dict[],
            false,
            null,
            vec[$rightToken],
        );

        // Both initially empty inboxes are written from separate connections.
        // The same explicit receipt key can be used independently in each stream.
        list($first, $second) = await Vec\map_async(
            vec[
                tuple($queue, $leftToken, $leftValue),
                tuple($other, $rightToken, $rightValue),
            ],
            async $send ==>
                await $send[0]->resumeWorkflow($send[1], $send[2], $receipt),
        );
        assert_token_resume(
            $first,
            \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
            $left,
        );
        assert_token_resume(
            $second,
            \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
            $right,
        );

        invariant(
            await $queue->workOne(),
            'Deliver one of the new token owners',
        );
        invariant(await $queue->workOne(), 'Deliver the other new token owner');
        foreach (
            dict[$left => $leftValue, $right => $rightValue] as $id => $value
        ) {
            $run = await \Laravel\Workflow\WorkflowRuns::show($db, $id);
            invariant(
                ($run['state'] ?? null) === 'completed' &&
                    ($run['output'] ?? null) === $value,
                'Parallel first appends preserve each stream’s value in round %d',
                $round,
            );
        }
    }
    invariant(
        !await $queue->workOne(),
        'Parallel first sends stage no extra work',
    );
}

async function active_workflow_start_keys(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $queue,
    \Illuminate\Database\Connection $peer,
): Awaitable<void> {
    $other = new Hacklar\JobQueue($peer, null, null, null, 'token-workflows');
    foreach (vec[$queue, $other] as $worker) {
        $worker->workflowResult('token.unique', async ($_flow, $input) ==> {
            if ($input === 'failed run')
                throw new \Laravel\Workflow\PermanentStepFailure(
                    'Intentional active-key failure',
                );
            return $input;
        });
    }
    $key = 'shared active start';
    $started = await Vec\map_async(
        vec[tuple($queue, 'first payload'), tuple($other, 'second payload')],
        async $request ==>
            await $request[0]->startUnique('token.unique', $key, $request[1]),
    );
    list($first, $second) = $started;
    invariant(
        $first['id'] === $second['id'] &&
            $first['existing'] !== $second['existing'],
        'Concurrent starts through separate connections create one active run',
    );
    invariant(await $queue->workOne(), 'The winning start delivers its job');
    invariant(
        !await $queue->workOne(),
        'The second caller does not stage another delivery',
    );
    $completed = await \Laravel\Workflow\WorkflowRuns::show($db, $first['id']);
    invariant(
        ($completed['output'] ?? null) ===
            ($first['existing'] ? 'second payload' : 'first payload'),
        'The matching caller does not replace the original run input',
    );

    $afterCompletion =
        await $queue->startUnique('token.unique', $key, 'cancelled run');
    invariant(
        !$afterCompletion['existing'] &&
            $afterCompletion['id'] !== $first['id'],
        'Completing the original run releases its active key',
    );
    invariant(
        await $queue->cancelWorkflow($afterCompletion['id']),
        'Cancel the replacement',
    );
    await $queue->workOne();
    $afterCancellation =
        await $queue->startUnique('token.unique', $key, 'failed run');
    invariant(
        !$afterCancellation['existing'] &&
            $afterCancellation['id'] !== $afterCompletion['id'],
        'Cancellation releases the active key',
    );
    await expect_job_failure<\Laravel\Workflow\PermanentStepFailure>($queue);
    $afterFailure =
        await $queue->startUnique('token.unique', $key, 'after failure');
    invariant(
        !$afterFailure['existing'] &&
            $afterFailure['id'] !== $afterCancellation['id'],
        'Permanent failure releases the active key',
    );
    invariant(
        await $queue->workOne(),
        'The run started after failure completes',
    );

    $claimed = 'active-key owner token';
    $free = 'active-key spare token';
    $owner = await $queue->startWorkflow(
        'token.once',
        $claimed,
        null,
        dict[],
        false,
        null,
        vec[$claimed],
    );
    await $db->transaction(async $tx ==> {
        try {
            await $queue->startUnique(
                'token.unique',
                'active conflict key',
                'discarded',
                dict[],
                false,
                null,
                vec[$free, $claimed],
                $tx,
            );
            invariant_violation('The new unique run claimed an owned token');
        } catch (\Laravel\Workflow\WorkflowTokenOwned $failure) {
            invariant(
                $failure->ownerId === $owner,
                'The conflict names the original token owner',
            );
        }
    });
    assert_token_resume(
        await $queue->resumeWorkflow($free, 'must stay unowned'),
        \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        null,
    );
    invariant(
        await $queue->cancelWorkflow($owner),
        'Close the separate token owner',
    );
    await $queue->workOne();
    invariant(
        !await $queue->workOne(),
        'The rolled-back unique start leaves no queue delivery',
    );
    $afterConflict = await $queue->startUnique(
        'token.unique',
        'active conflict key',
        'after conflict',
    );
    invariant(
        !$afterConflict['existing'],
        'A caught token conflict rolls back the new active key as well',
    );
    invariant(
        await $queue->workOne(),
        'The replacement started after conflict completes',
    );
    $actual =
        await \Laravel\Workflow\WorkflowRuns::show($db, $afterConflict['id']);
    invariant(
        ($actual['output'] ?? null) === 'after conflict',
        'Only the valid replacement executed',
    );

    $once = await $queue->startOnce(
        'token.unique',
        'permanent start key',
        'permanent',
    );
    invariant(await $queue->workOne(), 'Complete a permanent idempotent start');
    invariant(
        await $queue->startOnce(
            'token.unique',
            'permanent start key',
            'ignored',
        ) ===
            $once,
        'The permanent startOnce key still resolves to the completed run',
    );
    invariant(
        !await $queue->workOne(),
        'A duplicate startOnce creates no delivery',
    );

    if ($db->dialect() === Hacklar\Dialect::MYSQL) {
        list($owner, $matched) = await $db->transaction(async $tx ==> {
            await $tx->execute(
                Hacklar\Sql::raw('SELECT id FROM lara_workflow_runs LIMIT 1'),
            );
            $owner = await $other->startOnce(
                'token.unique',
                'snapshot start key',
                'committed on peer',
            );
            $matched = await $queue->startWorkflow(
                'token.unique',
                'ignored by current lookup',
                'snapshot start key',
                dict[],
                false,
                null,
                vec[],
                $tx,
            );
            return tuple($owner, $matched);
        });
        invariant(
            $owner === $matched,
            'A prior MySQL read view does not hide the permanent start just committed by a peer',
        );
        invariant(
            await $queue->workOne(),
            'Deliver the single peer-created workflow',
        );
        invariant(
            !await $queue->workOne(),
            'The caller with a prior read view stages no duplicate',
        );
    }
}
