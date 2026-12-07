namespace Hacklar\Test;

use namespace Hacklar;
use type HH\Lib\Ref;

type TypedApproval = shape(
    'approved' => bool,
    'details' => shape('votes' => int),
);

<<__EntryPoint>>
async function verify_typed_workflow_tokens(): Awaitable<void> {
    $db = await \App\connect(null, ':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        await typed_token_contract($db, false);
        await typed_token_contract($db, true);
        echo "Typed workflow tokens passed on SQL and memory\n";
    } finally {
        await $db->close();
    }
}

async function typed_token_contract(
    \Illuminate\Database\Connection $db,
    bool $memory,
): Awaitable<void> {
    $prefix = $memory ? 'typed-memory' : 'typed-sql';
    $queue = new Hacklar\JobQueue($db, null, null, null, $prefix);
    $failures = new Ref<dict<string, \Throwable>>(dict[]);
    $queue->workflowEvents()->failed()->listen(async $event ==> {
        $failures->value[$event->run->id] = $event->error;
    });
    if ($memory)
        $queue->withWorkflowDriver(
            new \Laravel\Workflow\MemoryWorkflowDriver(),
            $prefix,
        );

    $decision = new \Laravel\Workflow\TypedWorkflowToken<TypedApproval>(
        $prefix.'.decision',
    );
    $nullable =
        new \Laravel\Workflow\TypedWorkflowToken<?int>($prefix.'.nullable');
    $expiry = new \Laravel\Workflow\TypedWorkflowToken<?int>($prefix.'.expiry');
    $ordered =
        new \Laravel\Workflow\TypedWorkflowToken<?int>($prefix.'.ordered');
    invariant(
        \json_encode($decision) === \json_encode($decision->name()),
        'A typed token serializes as its canonical string name',
    );
    $decimal =
        new \Laravel\Workflow\TypedWorkflowToken<float>($prefix.'.decimal');
    invariant(
        $decimal->decode($decimal->encode(1.0)) === 1.0,
        'JSON encoding preserves intentionally floating point values',
    );
    $text = new \Laravel\Workflow\TypedWorkflowToken<string>($prefix.'.text');
    foreach (vec['', ' ', 'NULL', '+1', 'null,true'] as $bad) {
        try {
            $nullable->decode($bad);
            throw new \LogicException('Accepted invalid top-level JSON');
        } catch (\Laravel\Workflow\PermanentStepFailure $error) {
            invariant(
                $error->getMessage() === 'Malformed workflow token JSON',
                'Nullable JSON never mistakes invalid syntax for null',
            );
        }
    }
    try {
        $text->encode("\xff");
        throw new \LogicException('Encoded an invalid UTF-8 string');
    } catch (\InvalidArgumentException $_) {
    }

    $queue->workflowResult('typed.approval', async ($flow, $_) ==> {
        $typed = $flow->typedResumeToken<bool>('generated');
        $published =
            await $flow->valueStep('token-name', async () ==> $typed->name());
        invariant(
            $published === $flow->resumeToken('generated') &&
                $published === $typed->name(),
            'Run-scoped typed token names are stable across replays',
        );
        $outcome = await $flow->waitForTypedToken($decision);
        invariant(
            $outcome['approved'] && $outcome['details']['votes'] === 3,
            'A typed one-shot decodes its nested shape',
        );
        $null_value = await $flow->waitForTypedTokenWithin($nullable, 0);
        invariant(
            $null_value is nonnull && $null_value['value'] is null,
            'A delivered JSON null remains a present timeout outcome',
        );
        $absent = await $flow->waitForTypedTokenWithin($expiry, 0);
        invariant($absent is null, 'A timed-out one-shot has no outcome');

        $inbox = $flow->typedTokenInbox($ordered);
        $first = await $inbox->next();
        invariant($first === 9, 'Raw JSON shares the typed inbox wire format');
        $second = await $inbox->nextWithin(60);
        invariant(
            $second is nonnull && $second['value'] is null,
            'Timed inbox receives an ordered JSON null after replay',
        );
        invariant(
            await $inbox->nextWithin(0) is null,
            'The same inbox distinguishes timeout after the last value',
        );
        return 'done';
    });
    $queue->workflowResult(
        'typed.bad',
        ($flow, $name) ==> $flow->waitForTypedToken(
            new \Laravel\Workflow\TypedWorkflowToken<string>($name),
        ),
    );
    $queue->workflowResult('typed.wrong', async ($flow, $name) ==> {
        await $flow->waitForTypedToken(
            new \Laravel\Workflow\TypedWorkflowToken<TypedApproval>($name),
        );
        return 'decoded';
    });

    $claims = vec[
        $decision->name(),
        $nullable->name(),
        $expiry->name(),
        $ordered->name(),
    ];
    $value = shape('approved' => true, 'details' => shape('votes' => 3));
    if ($memory) {
        $id = await $queue->startWorkflow(
            'typed.approval',
            '',
            null,
            dict[],
            false,
            null,
            $claims,
        );
    } else {
        $id = await $db->transaction(
            async $tx ==> {
                $id = await $queue->startWorkflow(
                    'typed.approval',
                    '',
                    null,
                    dict[],
                    false,
                    null,
                    $claims,
                    $tx,
                );
                $resume = await $decision->resume(
                    $queue,
                    $value,
                    'decision',
                    $id,
                    $tx,
                );
                invariant(
                    $resume['run_id'] === $id &&
                        $resume['status'] ===
                            \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
                    'Typed resume can buffer within the SQL start transaction',
                );
                return $id;
            },
            1,
            $db->dialect() === Hacklar\Dialect::SQLITE,
        );
    }
    $sent = await $decision->resume($queue, $value, 'decision', $id);
    invariant(
        $sent['run_id'] === $id &&
            $sent['status'] === \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
        'An early typed resume is accepted or replayed without a duplicate receipt',
    );
    $wrong_owner = await $nullable->resume($queue, null, null, 'old-owner');
    invariant(
        $wrong_owner['status'] ===
            \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
        'Typed resume preserves owner-bound delivery',
    );
    $sent = await $nullable->resume($queue, null);
    invariant(
        $sent['run_id'] === $id,
        'A nullable typed payload can be delivered',
    );
    $raw = " \t9\n";
    $sent = await $queue->resumeWorkflow($ordered->name(), $raw, 'raw');
    invariant(
        $sent['run_id'] === $id,
        'Raw JSON can resume the same typed token',
    );
    if (!$memory) {
        invariant(
            await \Laravel\Workflow\WorkflowTokens::read(
                $db,
                $id,
                $decision->name(),
                1,
            ) ===
                $decision->encode($value),
            'Typed producers store their original encoded bytes',
        );
        invariant(
            await \Laravel\Workflow\WorkflowTokens::read(
                $db,
                $id,
                $decision->name(),
                2,
            ) is null,
            'Duplicate typed sends do not append',
        );
        invariant(
            await \Laravel\Workflow\WorkflowTokens::read(
                $db,
                $id,
                $ordered->name(),
                1,
            ) ===
                $raw,
            'Typed consumption has no effect on the raw stored JSON bytes',
        );
    }
    invariant(await $queue->workOne(), 'Workflow reaches its typed inbox wait');
    invariant(
        await $queue->waitingWorkflow($ordered->name()) === $id,
        'Typed inbox exposes the ordinary token wait and ordinal',
    );
    $late = await $ordered->resume($queue, null, 'last');
    invariant(
        $late['status'] === \Laravel\Workflow\WorkflowResumeStatus::DUE,
        'Typed inbox delivery wakes the suspended run',
    );
    invariant(await $queue->workOne(), 'The queued run replays typed reads');
    $done = await $queue->inspectWorkflow($id);
    invariant(
        ($done['state'] ?? null) === 'completed' &&
            ($done['output'] ?? null) === 'done',
        'The completed workflow returns its durable typed result',
    );

    foreach (
        dict[
            'typed.bad' => tuple('{', 'Malformed workflow token JSON'),
            'typed.wrong' => tuple(
                '{"approved":true,"details":{"votes":"3"}}',
                'Workflow token JSON has the wrong type',
            ),
        ] as $handler => list($bad, $message)
    ) {
        $name = $prefix.'.'.$handler;
        $id = await $queue->startWorkflow(
            $handler,
            $name,
            null,
            dict[],
            false,
            null,
            vec[$name],
        );
        await $queue->resumeWorkflow($name, $bad);
        try {
            invariant(
                await $queue->workOne(),
                'Run attempts to decode invalid JSON',
            );
        } catch (\Laravel\Workflow\PermanentStepFailure $error) {
            // The SQL worker reports its failure to the caller after settlement.
            invariant(
                !$memory && $error->getMessage() === $message,
                'Decode diagnostic',
            );
        }
        $failed = await $queue->inspectWorkflow($id);
        $error = $failures->value[$id] ?? null;
        invariant(
            ($failed['state'] ?? null) === 'failed' &&
                ($failed['last_error'] ?? null) ===
                    nameof \Laravel\Workflow\PermanentStepFailure &&
                $error?->getMessage() === $message,
            'Invalid stored JSON makes the workflow fail permanently',
        );
    }
}
