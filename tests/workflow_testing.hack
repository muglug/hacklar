namespace Hacklar\Test;

use namespace Hacklar;
use type HH\Lib\Ref;
use type Laravel\Workflow\Testing\WorkflowRun;

<<__EntryPoint>>
async function verify_workflow_testing(): Awaitable<void> {
    await test_workflow_travel_and_receipts();
    await test_workflow_timeout_isolation();
    await test_workflow_failure_inspection();
    echo "Queue-free workflow testing passed\n";
}

async function test_workflow_travel_and_receipts(): Awaitable<void> {
    $calls = new Ref(0);
    $token = 'expense decision';
    $at = 1700000000;
    await using (
        $run = await WorkflowRun::start(
            'approval',
            'expense 42',
            $queue ==> $queue->workflowResult('approval', async (
                $flow,
                $payload,
            ) ==> {
                $prepared = await $flow->valueStep('prepare', async () ==> {
                    $calls->value++;
                    return $payload;
                });
                await $flow->sleep('wait until morning', 3600);
                $inbox = $flow->tokenInbox($token);
                $first = await $inbox->next();
                $second = await $inbox->next();
                return $prepared.': '.$first.', '.$second;
            }),
            shape(
                'at' => $at,
                'tokens' => vec[$token],
                'attributes' => dict['team' => 'ops'],
            ),
        )
    ) {
        await $run->assertStatus('waiting');
        $sleep = await $run->snapshot();
        invariant(
            $calls->value === 1 &&
                $sleep['at'] === $at + 3600 &&
                $sleep['attributes'] === dict['team' => 'ops'],
            'Start advances the real handler through its first checkpoint',
        );
        $early = await $run->resume($token, 'first', 'receipt-1');
        invariant(
            $early['status'] ===
                \Laravel\Workflow\WorkflowResumeStatus::QUEUED &&
                $early['run_id'] === $run->id,
            'The start token buffers an early receipt during the sleep',
        );
        $run->travel(3599);
        invariant(
            !await $run->advance(),
            'The timer remains pending before its deadline',
        );
        $run->travel(1);
        invariant(await $run->advance(), 'Clock travel makes the timer ready');
        await $run->assertWaitingFor($token);
        $waiting = await $run->snapshot();
        invariant(
            ($waiting['waits'][0]['position'] ?? null) === 2,
            'The first buffered receipt advanced the inbox position',
        );
        $duplicate = await $run->resume($token, 'first', 'receipt-1');
        invariant(
            $duplicate['status'] ===
                \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
            'A duplicate request key does not fill the second inbox position',
        );
        await $run->assertWaitingFor($token);
        $due = await $run->resume($token, 'second', 'receipt-2');
        invariant(
            $due['status'] === \Laravel\Workflow\WorkflowResumeStatus::DUE,
            'The second receipt makes the wait ready',
        );
        await $run->assertStatus('completed');
        await $run->assertOutput('expense 42: first, second');
        $terminalAdvance = await $run->advance();
        invariant(
            $calls->value === 1 && !$terminalAdvance,
            'The handler reuses its checkpoint and a terminal run cannot advance',
        );
        $closed = await $run->resume($token, 'obsolete');
        invariant(
            $closed['status'] ===
                \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
            'A terminal run releases its token',
        );
    }
}

async function test_workflow_timeout_isolation(): Awaitable<void> {
    $token = 'shared token name';
    $register = (Hacklar\JobQueue $queue) ==> $queue->workflowResult(
        'timeout',
        async ($flow, $_) ==>
            (await $flow->waitForTokenWithin($token, 60)) ?? 'expired',
    );
    await using ($timed = await WorkflowRun::start('timeout', '', $register)) {
        await $timed->assertWaitingFor($token);
        await using (
            $responded = await WorkflowRun::start('timeout', '', $register)
        ) {
            await $responded->assertWaitingFor($token);
            $timed->travel(61);
            invariant(
                await $timed->advance(),
                'The timed wait can expire without a receipt',
            );
            await $timed->assertStatus('completed');
            await $timed->assertOutput('expired');
            invariant(
                !await $responded->advance(),
                'Clock travel does not affect a separate run',
            );
            await $responded->assertWaitingFor($token);
            $receipt = await $responded->resume($token, 'approved');
            invariant(
                $receipt['run_id'] === $responded->id,
                'The resume targets the owner in the isolated driver',
            );
            await $responded->assertOutput('approved');
        }
    }
}

async function test_workflow_failure_inspection(): Awaitable<void> {
    await using (
        $run = await WorkflowRun::start(
            'failure',
            '',
            $queue ==> $queue->workflowResult('failure', async (
                $_,
                $_payload,
            ) ==> {
                throw new \Laravel\Workflow\PermanentStepFailure(
                    'invalid fixture input',
                );
            }),
        )
    ) {
        await $run->assertStatus('failed');
        await $run->assertOutput(null);
        $failed = await $run->snapshot();
        $terminalAdvance = await $run->advance();
        invariant(
            $failed['error'] ===
                nameof \Laravel\Workflow\PermanentStepFailure &&
                !$terminalAdvance,
            'The terminal error is visible after the real handler fails',
        );
    }
}
