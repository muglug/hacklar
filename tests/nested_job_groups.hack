namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\{C, SecureRandom, Vec};
use namespace Hacklar;
use type HH\Lib\Ref;

const string NESTED_ORIGIN = 'nested-origin';
const string NESTED_MEMBERS = 'nested-members';
const string NESTED_CALLBACKS = 'nested-callbacks';

final class NestedGroupRollback extends \RuntimeException {}

final class NestedGroupFixture {
    public Hacklar\JobQueue $origin;
    public Hacklar\JobQueue $members;
    public Hacklar\JobQueue $callbacks;
    public vec<(string, Hacklar\JobAttempt)> $calls = vec[];
    public keyset<string> $fail = keyset[];
    public dict<string, Hacklar\ManagedJobHandler> $effects = dict[];
    public dict<string, Hacklar\JobOptions> $policy = dict[];
    public Hacklar\TypedJob<Models\Users> $missing;

    public function __construct(\Illuminate\Database\Connection $db) {
        $registry = new \Hacklar\QueueConnections('database', NESTED_ORIGIN);
        $connection = nested_member_connection();
        switch ($connection) {
            case 'database':
                break;
            case 'redis':
                $prefix = 'nested-groups:'.
                    SecureRandom\string(12, '0123456789abcdef').
                    ':';
                $peer = \App\redis($prefix);
                $registry->add(
                    $connection,
                    ($_db, $lane, $_short) ==>
                        new \Illuminate\Queue\RedisQueue($peer, $lane),
                    NESTED_MEMBERS,
                );
                break;
            case 'sqs':
                $registry->add(
                    $connection,
                    ($scope, $lane, $short) ==>
                        \App\sqsTransport($scope, 'sqs', $lane, $short),
                    NESTED_MEMBERS,
                );
                break;
            default:
                invariant_violation(
                    'Unknown nested member transport %s',
                    $connection,
                );
        }
        $this->origin = $registry->open($db, null, null, null, true);
        $this->members =
            $registry->open($db, $connection, NESTED_MEMBERS, null, true);
        $this->callbacks =
            $registry->open($db, null, NESTED_CALLBACKS, null, true);
        $this->missing = new Hacklar\TypedJob(
            'nested.model',
            Models\Users::jobModel()->required(),
        );
        foreach (
            vec[$this->origin, $this->members, $this->callbacks] as $worker
        ) {
            $worker->manage(
                'nested.record',
                async ($attempt, $value) ==> {
                    $this->calls[] = tuple($value, $attempt);
                    if (C\contains($this->fail, $value)) {
                        throw new Hacklar\FailJob(
                            'Intentional nested member failure',
                        );
                    }
                    if ($value === 'cancel batch') $attempt->cancelBatch();
                    $effect = $this->effects[$value] ?? null;
                    if ($effect is nonnull) await $effect($attempt, $value);
                },
                $value ==> $this->policy[$value] ?? shape('tries' => 1),
            );
            $worker->manageTyped(
                $this->missing,
                async ($_attempt, $_user) ==> {
                    invariant_violation(
                        'A deleted model reached the nested job handler',
                    );
                },
                $_ ==> shape('fail_when_missing_models' => false),
            );
        }
    }

    public function names(): vec<string> {
        return Vec\map($this->calls, $call ==> $call[0]);
    }
}

function nested_member_connection(): string {
    return \App\setting('LARA_NESTED_MEMBER_TRANSPORT', 'database');
}

function nested_entry(string $value, string $lane): Hacklar\GroupEntry {
    return shape(
        'name' => 'nested.record',
        'payload' => $value,
        'connection' =>
            $lane === NESTED_MEMBERS ? nested_member_connection() : 'database',
        'queue' => $lane,
    );
}

function nested_job(string $value, string $lane): Hacklar\GroupStep {
    return shape('job' => nested_entry($value, $lane));
}

async function nested_child_id(
    Hacklar\JobGroups $groups,
    string $parent,
    int $slot,
): Awaitable<string> {
    foreach (await $groups->children($parent) as $child) {
        if ($child['position'] === $slot) return $child['id'];
    }
    invariant_violation('No nested group at position %d', $slot);
}

<<__EntryPoint>>
async function nested_job_group_tests(): Awaitable<void> {
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $db = await (
        $mysql
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        $queue = new NestedGroupFixture($db);
        await nested_group_rollback($db, $queue);
        await recursive_nested_group($queue);
        await nested_group_terminal($queue, false);
        await nested_group_terminal($queue, true);
        await nested_group_callback_failure($queue);
        await nested_group_missing_model($db, $queue);
        await nested_group_retry($queue);
        await nested_group_cancel_from_branch($queue);
        await nested_group_prune($db, $queue);
        await nested_job_group_growth($db, $queue);
        await standalone_job_continuations($db, $queue);
        await routed_workflow_token($queue);
        echo 'Nested job groups passed on '.
            ($mysql ? 'MySQL' : 'SQLite').
            ' with '.
            nested_member_connection().
            " member queues\n";
    } finally {
        await $db->close();
    }
}

async function routed_workflow_token(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $receive = (
        \Laravel\Workflow\Workflow $workflow,
        string $token,
    ): Awaitable<?string> ==> $workflow->waitForToken($token);
    $queue->origin->workflowResult('nested.token', $receive);
    $queue->members->workflowResult('nested.token', $receive);
    await complete_routed_workflow($queue, 'nested.token.member');
    $state = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $state,
            \App\workflowMigrations($state->dialect()),
        );
        $queue->origin->withWorkflowStore($state, 'matrix');
        $queue->members->withWorkflowStore($state, 'matrix');
        await complete_routed_workflow($queue, 'nested.token.split');
    } finally {
        await $state->close();
    }
    $driver = new \Laravel\Workflow\MemoryWorkflowDriver();
    $queue->origin->withWorkflowDriver($driver, 'matrix-memory');
    $queue->members->withWorkflowDriver($driver, 'matrix-memory');
    await complete_routed_workflow($queue, 'nested.token.memory');
}

async function complete_routed_workflow(
    NestedGroupFixture $queue,
    string $token,
): Awaitable<void> {
    $id = await $queue->members->startWorkflow('nested.token', $token, null);
    invariant(
        await $queue->members->workOne(),
        'The member worker reaches the token wait',
    );
    invariant(
        await $queue->origin->waitingWorkflow($token) === $id,
        'Token lookup spans queue routes',
    );
    $message = await $queue->origin
        ->resumeWorkflow($token, 'member route resume');
    invariant(
        $message['status'] === \Laravel\Workflow\WorkflowResumeStatus::DUE,
        'A global resume matches the existing wait',
    );
    invariant(
        !await $queue->origin->workOne(),
        'Only the original queue can stage the token wake',
    );
    invariant(
        await $queue->members->workOne(),
        'The member worker claims the token wake',
    );
    $run = await $queue->members->inspectWorkflow($id);
    invariant(
        ($run['state'] ?? null) === 'completed' &&
            ($run['output'] ?? null) === 'member route resume',
        'The provider wake completes the intended workflow',
    );
}

async function nested_group_rollback(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
): Awaitable<void> {
    $groups = $queue->origin->groups();
    $batch = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[nested_job('never', NESTED_MEMBERS)],
        nested_entry('never callback', NESTED_CALLBACKS),
    );
    $chain = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::CHAIN,
        vec[shape('group' => $batch), nested_job('never tail', NESTED_ORIGIN)],
    );
    $rolled = new Ref<?string>(null);
    try {
        await $db->transaction(async $tx ==> {
            $rolled->value = await $groups->dispatchPlan($chain, $tx);
            throw new NestedGroupRollback();
        });
    } catch (NestedGroupRollback $_) {
    }
    $id = $rolled->value as nonnull;
    invariant(
        await $groups->progress($id) is null,
        'Rollback removes the root progress row',
    );
    $children = await $db->execute(
        Hacklar\Sql::raw('SELECT id FROM lara_job_groups WHERE graph_root = ')
            ->then(Hacklar\Sql::value($id)),
    );
    invariant(
        $children['rows'] === vec[],
        'Rollback removes all descendant groups',
    );
    invariant(
        !await $queue->origin->workOne(),
        'Rollback leaves no origin continuation',
    );
    invariant(
        !await $queue->members->workOne(),
        'Rollback leaves no batch delivery',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'Rollback leaves no callback',
    );
}

async function recursive_nested_group(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $inner = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[
            nested_job('bb1', NESTED_ORIGIN),
            nested_job('bb2', NESTED_MEMBERS),
        ],
        nested_entry('inner then', NESTED_CALLBACKS),
    );
    $branch = new Hacklar\JobGroupPlan(Hacklar\JobGroupMode::CHAIN, vec[
        nested_job('bc1', NESTED_MEMBERS),
        shape('group' => $inner),
        nested_job('bc2', NESTED_MEMBERS),
    ]);
    $outer = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[nested_job('b1', NESTED_ORIGIN), shape('group' => $branch)],
        nested_entry('outer then', NESTED_CALLBACKS),
    );
    $root = new Hacklar\JobGroupPlan(Hacklar\JobGroupMode::CHAIN, vec[
        nested_job('c1', NESTED_ORIGIN),
        shape('group' => $outer),
        nested_job('c2', NESTED_ORIGIN),
    ]);
    $groups = $queue->origin->groups();
    $rootId = await $groups->dispatchPlan($root);
    invariant(
        !await $queue->members->workOne(),
        'An inactive batch has no delivery before the root head',
    );
    invariant(await $queue->origin->workOne(), 'Run the root head');
    $outerId = await nested_child_id($groups, $rootId, 1);
    $branchId = await nested_child_id($groups, $outerId, 1);
    invariant(
        await $queue->origin->workOne(),
        'Run the independent batch item',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The root tail and inner batch still wait',
    );
    invariant(await $queue->members->workOne(), 'Run the batch branch head');
    $innerId = await nested_child_id($groups, $branchId, 1);
    $branchChildren = await $groups->children($branchId);
    invariant(
        Vec\map(
            $branchChildren,
            $child ==> tuple($child['id'], $child['position'], $child['mode']),
        ) ===
            vec[tuple($innerId, 1, Hacklar\JobGroupMode::BATCH)],
        'Child inspection reports direct structural steps and their modes',
    );
    invariant(
        await $queue->origin->workOne(),
        'Run the first inner batch member',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'Both inner batch members gate completion',
    );
    invariant(
        await $queue->members->workOne(),
        'Run the second inner batch member',
    );
    invariant(
        !await $queue->members->workOne(),
        'The branch tail waits for the inner callback',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'Run the routed inner callback',
    );
    invariant(
        await $queue->members->workOne(),
        'Resume the branch after its inner batch',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The root tail waits for the outer callback',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'Run the routed outer callback',
    );
    invariant(
        await $queue->origin->workOne(),
        'Resume and finish the root chain',
    );
    invariant(!await $queue->origin->workOne(), 'The root only resumes once');
    $actual = Vec\map(
        $queue->calls,
        $call ==> tuple($call[0], $call[1]->queue, $call[1]->batchId()),
    );
    foreach ($queue->calls as list($_value, $attempt)) {
        invariant(
            $attempt->connection ===
                (
                    $attempt->queue === NESTED_MEMBERS
                        ? nested_member_connection()
                        : 'database'
                ),
            'The handler sees its real provider route',
        );
    }
    invariant(
        $actual ===
            vec[
                tuple('c1', NESTED_ORIGIN, null),
                tuple('b1', NESTED_ORIGIN, $outerId),
                tuple('bc1', NESTED_MEMBERS, $outerId),
                tuple('bb1', NESTED_ORIGIN, $innerId),
                tuple('bb2', NESTED_MEMBERS, $innerId),
                tuple('inner then', NESTED_CALLBACKS, null),
                tuple('bc2', NESTED_MEMBERS, $outerId),
                tuple('outer then', NESTED_CALLBACKS, null),
                tuple('c2', NESTED_ORIGIN, null),
            ],
        'Nested members execute in order with their nearest batch ID and explicit lane',
    );
    foreach (
        dict[$rootId => 3, $outerId => 4, $innerId => 2] as $id => $count
    ) {
        $progress = (await $groups->progress($id)) as nonnull;
        invariant(
            $progress['finished'] &&
                $progress['total'] === $count &&
                $progress['completed'] === $count &&
                $progress['failed'] === 0,
            'Expected %d completed %s steps, got %d of %d, with %d failed',
            $count,
            $progress['mode'],
            $progress['completed'],
            $progress['total'],
            $progress['failed'],
        );
    }
}

async function nested_group_terminal(
    NestedGroupFixture $queue,
    bool $allow,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->fail = keyset['bad member'];
    $child = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[
            nested_job('bad member', NESTED_MEMBERS),
            nested_job('sibling', NESTED_ORIGIN),
        ],
        nested_entry('batch then', NESTED_CALLBACKS),
        shape(
            'allow_failures' => $allow,
            'catch' => vec[nested_entry('batch catch', NESTED_CALLBACKS)],
            'finally' => vec[nested_entry('batch finally', NESTED_CALLBACKS)],
        ),
    );
    $root = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::CHAIN,
        vec[shape('group' => $child), nested_job('grand tail', NESTED_ORIGIN)],
        null,
        shape('catch' => vec[nested_entry('chain catch', NESTED_CALLBACKS)]),
    );
    $groups = $queue->origin->groups();
    $id = await $groups->dispatchPlan($root);
    $childId = await nested_child_id($groups, $id, 0);
    await expect_job_failure<Hacklar\FailJob>($queue->members);
    // The origin has a sibling delivery. Cancellation may eagerly drop its row or
    // leave a stale delivery for the worker to acknowledge.
    $ran = await $queue->origin->workOne();
    invariant(!$allow || $ran, 'An allowed-failure batch runs its sibling');
    invariant(
        !await $queue->origin->workOne(),
        'The parent tail waits for batch callbacks',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'The failed batch runs catch',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'The failed batch runs finally',
    );
    if ($allow) {
        invariant(
            await $queue->origin->workOne(),
            'Allowed child failure still advances its chain',
        );
        invariant(
            $queue->names()[4] === 'grand tail',
            'Callbacks finish before the parent tail',
        );
    } else {
        invariant(
            await $queue->callbacks->workOne(),
            'A fatal child failure reaches the parent catch',
        );
        invariant(
            $queue->names() ===
                vec[
                    'bad member',
                    'batch catch',
                    'batch finally',
                    'chain catch',
                ],
            'A failed child runs catch before finally and parent propagation',
        );
    }
    invariant(
        !await $queue->origin->workOne(),
        'The root creates no extra deliveries',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'The child success callback is suppressed',
    );
    $seen = $allow
        ? vec[
            'bad member',
            'batch catch',
            'batch finally',
            'grand tail',
            'sibling',
        ]
        : vec['bad member', 'batch catch', 'batch finally', 'chain catch'];
    invariant(
        Vec\sort($queue->names()) === $seen,
        'Child failure policy controls the sibling and parent tail',
    );
    $childProgress = (await $groups->progress($childId)) as nonnull;
    $rootProgress = (await $groups->progress($id)) as nonnull;
    invariant(
        $childProgress['finished'] &&
            $childProgress['failed'] === 1 &&
            $childProgress['cancelled'] === !$allow &&
            $rootProgress['finished'],
        'The child and parent both settle using the child failure policy',
    );
    if (!$allow) return;

    $queue->calls = vec[];
    $queue->fail = keyset[];
    invariant(
        await $groups->retryFailed($childId) === 1,
        'An allowed-failure child can retry after its parent has advanced',
    );
    invariant(
        await $queue->members->workOne(),
        'Retry the child leaf on its route',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'A successful retry runs the child success callback',
    );
    invariant(await $queue->callbacks->workOne(), 'The child settles again');
    invariant(
        !await $queue->origin->workOne(),
        'Retry cannot replay an already-advanced parent tail',
    );
    $childProgress = (await $groups->progress($childId)) as nonnull;
    invariant(
        $childProgress['finished'] &&
            $childProgress['completed'] === 2 &&
            $childProgress['failed'] === 0 &&
            $queue->names() ===
                vec['bad member', 'batch then', 'batch finally'],
        'Retry clears only the child failure and settles its callbacks in order',
    );
}

async function nested_group_callback_failure(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->fail = keyset['failed callback'];
    $batch = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[nested_job('callback member', NESTED_MEMBERS)],
        nested_entry('failed callback', NESTED_CALLBACKS),
        shape(
            'finally' => vec[nested_entry('next callback', NESTED_CALLBACKS)],
        ),
    );
    $chain = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::CHAIN,
        vec[
            shape('group' => $batch),
            nested_job('after callbacks', NESTED_ORIGIN),
        ],
    );
    $groups = $queue->origin->groups();
    $id = await $groups->dispatchPlan($chain);
    invariant(
        await $queue->members->workOne(),
        'Complete the child batch member',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The continuation waits for callbacks',
    );
    await expect_job_failure<Hacklar\FailJob>($queue->callbacks);
    invariant(
        !await $queue->origin->workOne(),
        'The continuation waits for the remaining callback',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'A terminal callback failure releases the next callback',
    );
    invariant(
        await $queue->origin->workOne(),
        'Advance the parent after the last callback',
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['finished'] &&
            $progress['failed'] === 0 &&
            $queue->names() ===
                vec[
                    'callback member',
                    'failed callback',
                    'next callback',
                    'after callbacks',
                ],
        'Callback failures are reported independently and cannot strand or fail the chain',
    );
}

async function nested_group_missing_model(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $user = await created_worker_user($db, 85127, 'Nested model fixture');
    await $user->delete();
    $missing = $queue->missing->entry($user);
    $missing['connection'] = nested_member_connection();
    $missing['queue'] = NESTED_MEMBERS;
    $branch = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::CHAIN,
        vec[
            shape('job' => $missing),
            nested_job('missing tail', NESTED_MEMBERS),
        ],
        null,
        shape(
            'catch' =>
                vec[nested_entry('missing chain catch', NESTED_CALLBACKS)],
        ),
    );
    $plan = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('group' => $branch),
            nested_job('model sibling', NESTED_ORIGIN),
        ],
        nested_entry('model batch then', NESTED_CALLBACKS),
        shape(
            'catch' =>
                vec[nested_entry('missing batch catch', NESTED_CALLBACKS)],
        ),
    );
    $groups = $queue->origin->groups();
    $id = await $groups->dispatchPlan($plan);
    invariant(
        await $queue->members->workOne(),
        'Consume the missing-model member',
    );
    invariant(
        !await $queue->members->workOne(),
        'Skip the rest of the missing-model branch',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'The batch still waits for unaffected siblings',
    );
    invariant(
        await $queue->origin->workOne(),
        'Run the sibling in another batch branch',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'Run the enclosing batch success callback',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'A missing model does not call failure callbacks',
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['finished'] &&
            !$progress['cancelled'] &&
            $progress['total'] === 3 &&
            $progress['completed'] === 3 &&
            $progress['failed'] === 0 &&
            $queue->names() === vec['model sibling', 'model batch then'],
        'The missing member and its suffix count as skipped without failing the batch',
    );
}

async function nested_group_retry(NestedGroupFixture $queue): Awaitable<void> {
    $queue->calls = vec[];
    $queue->fail = keyset['retry member'];
    $branch = new Hacklar\JobGroupPlan(Hacklar\JobGroupMode::CHAIN, vec[
        nested_job('retry prefix', NESTED_ORIGIN),
        nested_job('retry member', NESTED_MEMBERS),
        nested_job('retry suffix', NESTED_MEMBERS),
    ]);
    $batch = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('group' => $branch),
            nested_job('retry sibling', NESTED_ORIGIN),
        ],
        nested_entry('retry then', NESTED_CALLBACKS),
        shape(
            'allow_failures' => true,
            'finally' => vec[nested_entry('retry finally', NESTED_CALLBACKS)],
        ),
    );
    $groups = $queue->origin->groups();
    $id = await $groups->dispatchPlan($batch);
    invariant(
        !await $queue->members->workOne(),
        'The failed lane waits for the prefix',
    );
    invariant(
        await $queue->origin->workOne(),
        'Run the prefix or independent sibling',
    );
    invariant(
        await $queue->origin->workOne(),
        'Run the remaining origin member',
    );
    await expect_job_failure<Hacklar\FailJob>($queue->members);
    invariant(
        !await $queue->members->workOne(),
        'The failed branch does not stage its suffix',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'The allowed-failure batch settles initially',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'Failed batch suppresses then',
    );
    $failed = (await $groups->progress($id)) as nonnull;
    invariant(
        $failed['finished'] &&
            $failed['total'] === 4 &&
            $failed['failed'] === 1,
        'Failure leaves one retryable job and a settled batch',
    );
    $branchId = await nested_child_id($groups, $id, 0);
    $failures = await $groups->failures($id);
    invariant(
        C\count($failures) === 1 &&
            ($failures[0]['group_id'] ?? null) === $branchId &&
            ($failures[0]['position'] ?? null) === 1 &&
            ($failures[0]['name'] ?? null) === 'nested.record',
        'Batch failure inspection identifies the real branch job and its position',
    );
    $queue->fail = keyset[];
    invariant(
        await $queue->members->groups()->retryFailed($id) === 0,
        'A member route cannot retry the batch belonging to a different origin',
    );
    invariant(
        await $groups->retryFailed($id) === 1,
        'Retry the failed leaf in the branch',
    );
    invariant(
        !await $queue->origin->workOne(),
        'Retry does not replay successful jobs',
    );
    invariant(
        await $queue->members->workOne(),
        'Retry uses the failed leaf route',
    );
    $inFlight = (await $groups->progress($id)) as nonnull;
    invariant(
        !$inFlight['finished'] && $inFlight['failed'] === 0,
        'Retry success revives a pending suffix',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'Callbacks still wait for the revived suffix',
    );
    invariant(await $queue->members->workOne(), 'Run the revived suffix');
    invariant(
        await $queue->callbacks->workOne(),
        'Run the first successful settlement callback',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'Run the second successful settlement callback',
    );
    invariant(
        !await $queue->members->workOne(),
        'The retried chain completes once',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'The callback sequence completes once',
    );
    $after = (await $groups->progress($id)) as nonnull;
    list($_firstName, $first) = $queue->calls[2];
    list($_retryName, $retry) = $queue->calls[4];
    invariant(
        $after['finished'] &&
            $after['completed'] === 4 &&
            $after['failed'] === 0 &&
            $first->id !== $retry->id &&
            $first->number === 1 &&
            $retry->number === 1 &&
            $first->batchId() === $id &&
            $retry->batchId() === $id &&
            Vec\sort($queue->names()) ===
                vec[
                    'retry finally',
                    'retry finally',
                    'retry member',
                    'retry member',
                    'retry prefix',
                    'retry sibling',
                    'retry suffix',
                    'retry then',
                ],
        'A fresh delivery preserves branch identity and completed work',
    );
}

async function nested_group_cancel_from_branch(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->fail = keyset[];
    $dormant = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[nested_job('dormant work', NESTED_ORIGIN)],
        null,
        shape(
            'finally' => vec[nested_entry('dormant finally', NESTED_CALLBACKS)],
        ),
    );
    $cancelling = new Hacklar\JobGroupPlan(Hacklar\JobGroupMode::CHAIN, vec[
        nested_job('cancel batch', NESTED_MEMBERS),
        shape('group' => $dormant),
        nested_job('cancelling branch tail', NESTED_MEMBERS),
    ]);
    $active = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[nested_job('active inner work', NESTED_ORIGIN)],
        nested_entry('active inner then', NESTED_CALLBACKS),
        shape(
            'catch' =>
                vec[nested_entry('active inner catch', NESTED_CALLBACKS)],
            'finally' =>
                vec[nested_entry('active inner finally', NESTED_CALLBACKS)],
        ),
    );
    $parallel = new Hacklar\JobGroupPlan(Hacklar\JobGroupMode::CHAIN, vec[
        shape('group' => $active),
        nested_job('parallel branch tail', NESTED_MEMBERS),
    ]);
    $batch = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[
            shape('group' => $cancelling),
            shape('group' => $parallel),
            nested_job('cancel sibling', NESTED_ORIGIN),
        ],
        nested_entry('enclosing then', NESTED_CALLBACKS),
        shape(
            'catch' => vec[nested_entry('enclosing catch', NESTED_CALLBACKS)],
            'finally' =>
                vec[nested_entry('enclosing finally', NESTED_CALLBACKS)],
        ),
    );
    $root = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::CHAIN,
        vec[
            shape('group' => $batch),
            nested_job('cancel root tail', NESTED_ORIGIN),
        ],
        null,
        shape(
            'catch' => vec[nested_entry('root catch', NESTED_CALLBACKS)],
            'finally' => vec[nested_entry('root finally', NESTED_CALLBACKS)],
        ),
    );
    $groups = $queue->origin->groups();
    $rootId = await $groups->dispatchPlan($root);
    $batchId = await nested_child_id($groups, $rootId, 0);
    $branches = await $groups->children($batchId);
    invariant(
        Vec\map(
            $branches,
            $child ==> tuple($child['position'], $child['mode']),
        ) ===
            vec[
                tuple(0, Hacklar\JobGroupMode::CHAIN),
                tuple(1, Hacklar\JobGroupMode::CHAIN),
            ],
        'Child inspection reports branch steps in position order',
    );
    $dormantId = await nested_child_id($groups, $branches[0]['id'], 1);
    $activeId = await nested_child_id($groups, $branches[1]['id'], 0);
    $ready = await $queue->origin->status();
    invariant(
        $ready['ready'] === 2,
        'The sibling and active inner batch already have deliveries',
    );
    invariant(
        await $queue->members->workOne(),
        'The branch leaf cancels its batch',
    );
    // Acknowledging a cancelled delivery may still count as work for the worker.
    for ($i = 0; $i < 2; $i++) {
        $worked = await $queue->origin->workOne();
        if (!$worked) break;
    }
    for ($i = 0; $i < 3; $i++) {
        invariant(
            await $queue->callbacks->workOne(),
            'Each active group finishes its finally callback',
        );
    }
    invariant(
        !await $queue->origin->workOne(),
        'The root tail stays skipped after callbacks',
    );
    invariant(
        !await $queue->members->workOne(),
        'Neither branch advances after cancellation',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'Cancellation suppresses then and catch and skips dormant finally',
    );
    invariant(
        $queue->calls[0][1]->batchId() === $batchId &&
            Vec\sort($queue->names()) ===
                vec[
                    'active inner finally',
                    'cancel batch',
                    'enclosing finally',
                    'root finally',
                ],
        'Cancellation targets the nearest batch and only active groups run finally',
    );
    foreach (vec[$rootId, $batchId, $activeId, $dormantId] as $id) {
        $progress = (await $groups->progress($id)) as nonnull;
        invariant(
            $progress['finished'] && $progress['cancelled'],
            'Cancelled graph nodes settle',
        );
    }
}

async function nested_group_prune(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->fail = keyset['prune member'];
    $groups = $queue->origin->groups();
    await $groups->prune(\time());
    $child = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[nested_job('prune member', NESTED_MEMBERS)],
        nested_entry('prune callback', NESTED_CALLBACKS),
        shape('allow_failures' => true),
    );
    $chain = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::CHAIN,
        vec[shape('group' => $child), nested_job('prune tail', NESTED_ORIGIN)],
    );
    $rootId = await $groups->dispatchPlan($chain);
    $childId = await nested_child_id($groups, $rootId, 0);
    await expect_job_failure<Hacklar\FailJob>($queue->members);
    invariant(
        await $queue->origin->workOne(),
        'The initial allowed failure lets the root finish',
    );
    $queue->fail = keyset[];
    invariant(
        await $groups->retryFailed($childId) === 1,
        'Reopen the child while the root stays finished',
    );
    invariant(
        await $queue->members->workOne(),
        'Retry leaves its completion callback pending',
    );
    $rootProgress = (await $groups->progress($rootId)) as nonnull;
    $childProgress = (await $groups->progress($childId)) as nonnull;
    invariant(
        $rootProgress['finished'] &&
            !$childProgress['finished'] &&
            $childProgress['completed'] === 1,
        'Only the child callback prevents graph retention from expiring',
    );
    invariant(
        await $groups->prune(\time()) === 0,
        'Prune retains the graph while its nested callback is pending',
    );
    invariant(
        await nested_child_id($groups, $rootId, 0) === $childId,
        'Prune preserves the parent-child link',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'The retained callback can finish the child',
    );
    invariant(
        await $groups->prune(\time()) === 1,
        'Prune removes one completed connected graph',
    );
    invariant(
        await $groups->progress($rootId) is null,
        'Prune removed the root',
    );
    invariant(
        await $groups->progress($childId) is null,
        'Prune removed the child',
    );
    invariant(
        await $groups->children($rootId) === vec[],
        'Prune removed the parent-child link',
    );
    $rows = await $db->execute(
        Hacklar\Sql::raw('SELECT id FROM lara_job_group_history WHERE ')
            ->then(Hacklar\Sql::inList('id', vec[$rootId, $childId]))
            ->then(Hacklar\Sql::raw(
                ' UNION ALL SELECT group_id AS id FROM lara_job_items WHERE ',
            ))
            ->then(Hacklar\Sql::inList('group_id', vec[$rootId, $childId])),
    );
    invariant(
        $rows['rows'] === vec[],
        'Prune removed the graph history and member rows',
    );
    invariant(
        !await $queue->origin->workOne(),
        'Finishing the nested callback cannot replay the root tail',
    );
}
