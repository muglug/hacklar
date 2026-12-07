namespace Hacklar\Test;

use namespace HH\Lib\C;
use namespace Hacklar;
use type HH\Lib\Ref;
use type Laravel\Workflow\Testing\WorkflowRun;

<<__EntryPoint>>
async function verify_workflow_step_testing(): Awaitable<void> {
    await workflow_step_stub_contract();
    await workflow_step_retry_contract();
    echo "Workflow step replacements, retries, and replay assertions passed\n";
}

async function workflow_step_stub_contract(): Awaitable<void> {
    $actual = new Ref<vec<string>>(vec[]);
    $register = (Hacklar\JobQueue $queue) ==> $queue->workflowResult(
        'stubbed',
        async ($flow, $_) ==> {
            $value = await $flow->valueStep('calculate', async () ==> {
                $actual->value[] = 'calculate';
                return 'real value';
            });
            $external = await $flow->externalStep('publish', async $key ==> {
                invariant(
                    $key !== '',
                    'External step receives the idempotency key',
                );
                $actual->value[] = 'publish';
                return 'real publish';
            });
            $retried = await $flow->retryValueStep(
                'charge',
                async $_attempt ==> {
                    $actual->value[] = 'charge';
                    return 'real charge';
                },
            );
            await $flow->valueStep('prepare', async () ==> {
                $actual->value[] = 'prepare';
                return '';
            });
            await $flow->sleep('deliver later', 15);
            return $value.'|'.$external.'|'.$retried;
        },
    );
    await using (
        $run = await WorkflowRun::start('stubbed', '', $register, shape(
            'at' => 100,
            'steps' => dict[
                'calculate' => "\0\xff",
                'publish' => '',
                'charge' => 'fake charge',
                'unreached' => 'unused',
            ],
        ))
    ) {
        await $run->assertStatus('waiting');
        foreach (vec['calculate', 'publish', 'charge'] as $name) {
            $run->assertStepRan($name);
            $run->assertStepTries($name, 0);
        }
        $run->assertStepNotRan('unreached');
        $run->assertStepNotRan('deliver later');
        $run->assertStepTries('prepare', 1);
        $steps = $run->steps();
        invariant(
            $actual->value === vec['prepare'] &&
                C\count($steps) === 4 &&
                $steps[0]['output'] === "\0\xff" &&
                $steps[1]['output'] === '' &&
                $steps[1]['kind'] === 'external' &&
                $steps[2]['kind'] === 'retry',
            'Replacements complete at zero tries and preserve opaque and empty strings',
        );
        $run->travel(15);
        invariant(await $run->advance(), 'The workflow replays after sleeping');
        await $run->assertOutput("\0\xff".'||fake charge');
        invariant(
            $run->steps() === $steps && $actual->value === vec['prepare'],
            'Replaying saved outputs never calls replacements or increments tries',
        );
    }
    await using (
        $isolated = await WorkflowRun::start('stubbed', '', $register)
    ) {
        invariant(
            $actual->value ===
                vec['prepare', 'calculate', 'publish', 'charge', 'prepare'],
            'A separate workflow run calls its own unstubbed actions',
        );
        foreach (vec['calculate', 'publish', 'charge', 'prepare'] as $name)
            $isolated->assertStepTries($name, 1);
    }
}

async function workflow_step_retry_contract(): Awaitable<void> {
    $actual = new Ref<vec<int>>(vec[]);
    $register = (Hacklar\JobQueue $queue) ==> $queue->workflowResult(
        'retrying',
        async ($flow, $mode) ==> {
            $result = await $flow->retryValueStep(
                'fetch order',
                async (\Laravel\Workflow\StepAttempt $attempt) ==> {
                    $actual->value[] = $attempt['attempt'];
                    if ($attempt['attempt'] === 1)
                        throw new \DomainException('temporary failure');
                    if ($mode === 'fail')
                        throw new \DomainException('permanent fixture failure');
                    return 'success';
                },
                2,
                vec[10],
            );
            await $flow->sleep('retain result', 5);
            return $result;
        },
    );
    await using (
        $run = await WorkflowRun::start(
            'retrying',
            'pass',
            $register,
            shape('at' => 300),
        )
    ) {
        await $run->assertRetrying('fetch order');
        $run->assertStepTries('fetch order', 1);
        $step = C\firstx($run->steps('fetch order'));
        invariant(
            $step['status'] === 'retrying' &&
                $step['error'] === 'temporary failure' &&
                $step['resume_at'] === 310,
            'Retry snapshot records the failed try and backoff',
        );
        $run->travel(9);
        invariant(
            !await $run->advance(),
            'Early advance stays behind the backoff',
        );
        $run->assertStepTries('fetch order', 1);
        $run->travel(1);
        invariant(await $run->advance(), 'A due retry advances');
        $run->assertStepRan('fetch order');
        $run->assertStepTries('fetch order', 2);
        $run->travel(5);
        invariant(await $run->advance(), 'A later advance replays the result');
        await $run->assertOutput('success');
        $run->assertStepTries('fetch order', 2);
        invariant($actual->value === vec[1, 2], 'Only two callbacks ran');
    }
    await using (
        $failed = await WorkflowRun::start('retrying', 'fail', $register)
    ) {
        await $failed->assertRetrying('fetch order');
        $failed->travel(10);
        invariant(await $failed->advance(), 'Terminal retry advances');
        await $failed->assertStatus('failed');
        $failed->assertStepTries('fetch order', 2);
        $step = C\firstx($failed->steps('fetch order'));
        invariant(
            $step['status'] === 'failed' &&
                $step['error'] === 'permanent fixture failure' &&
                $step['resume_at'] is null &&
                $step['output'] is null,
            'An exhausted step retains its failure snapshot',
        );
    }
}
