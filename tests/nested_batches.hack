namespace Hacklar\Test;

use namespace HH\Lib\{C, SecureRandom, Vec};
use namespace Hacklar;

const string NESTED_ORIGIN = 'nested-origin';
const string NESTED_MEMBERS = 'nested-members';

/**
 * Laravel batches and chains across queue routes: chains on the database
 * origin queue hold batches whose jobs run on a member queue served by the
 * transport LARA_NESTED_MEMBER_TRANSPORT names (database, redis or sqs).
 * This replaces the nested job group tests; the group features Laravel
 * lacks (queued callbacks, child inspection, group-level routes) are gone.
 */
final class NestedBatchFixture {
    public Hacklar\JobQueue $origin;
    public Hacklar\JobQueue $members;
    public \Illuminate\Bus\Dispatcher $bus;
    public vec<(string, \Illuminate\Queue\Jobs\Job)> $calls = vec[];
    public vec<string> $callbacks = vec[];
    public keyset<string> $fail = keyset[];
    public dict<string, Hacklar\ManagedJobHandler> $effects = dict[];

    public function __construct(\Illuminate\Database\Connection $db) {
        $registry = new \Hacklar\QueueConnections('database', NESTED_ORIGIN);
        $connection = nested_member_connection();
        switch ($connection) {
            case 'database':
                break;
            case 'redis':
                $prefix = 'nested-batches:'.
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
        $this->bus = bind_test_batches($db, $this->origin);
        foreach (vec[$this->origin, $this->members] as $worker) {
            $worker->manage(
                'nested.record',
                async ($attempt, $value) ==> {
                    $this->calls[] = tuple($value, $attempt);
                    if (C\contains($this->fail, $value))
                        throw new \Illuminate\Queue\ManuallyFailedException(
                            'Intentional nested batch failure',
                        );
                    $effect = $this->effects[$value] ?? null;
                    if ($effect is nonnull) await $effect($attempt, $value);
                },
                $_ ==> shape('tries' => 1),
            );
        }
        foreach (vec['then', 'catch', 'finally', 'progress'] as $kind)
            \HackCompat\Bus\BatchCallbacks::register(
                'nested.'.$kind,
                async ($batch, $failure) ==> {
                    $this->callbacks[] = $kind.
                        ':'.
                        $batch->name.
                        ($failure is null ? '' : ':'.$failure->getMessage());
                },
            );
    }

    public function names(): vec<string> {
        return Vec\map($this->calls, $call ==> $call[0]);
    }

    public function reset(): void {
        $this->calls = vec[];
        $this->callbacks = vec[];
        $this->fail = keyset[];
        $this->effects = dict[];
    }
}

function nested_member_connection(): string {
    return \App\setting('LARA_NESTED_MEMBER_TRANSPORT', 'database');
}

// A job on the origin queue.
function nested_origin(string $value): Hacklar\QueuedCommand {
    return test_command('nested.record', $value);
}

// A job on the member queue, routed there by its own connection and queue.
function nested_member(string $value): Hacklar\QueuedCommand {
    return new Hacklar\QueuedCommand(
        shape('name' => 'nested.record', 'payload' => $value),
        nested_member_connection(),
        NESTED_MEMBERS,
    );
}

// A pending batch whose jobs run on the member queue.
function nested_batch(
    NestedBatchFixture $queue,
    string $name,
    vec<\Illuminate\Bus\BatchJob> $jobs,
): \Illuminate\Bus\PendingBatch {
    return $queue->bus
        ->batch($jobs)
        ->name($name)
        ->onConnection(nested_member_connection())
        ->onQueue(NESTED_MEMBERS);
}

async function nested_work(
    Hacklar\JobQueue $worker,
    int $count,
    string $message,
): Awaitable<void> {
    for ($i = 0; $i < $count; $i++)
        invariant(await $worker->workOne(), '%s (%d)', $message, $i + 1);
}

<<__EntryPoint>>
async function nested_batch_tests(): Awaitable<void> {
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
        $queue = new NestedBatchFixture($db);
        await chain_with_nested_batch($queue);
        await nested_batch_failure($queue, false);
        await nested_batch_failure($queue, true);
        await nested_batch_cancel_from_job($queue);
        await nested_batch_growth($queue);
        await nested_batch_prune($db, $queue);
        echo 'Nested batches passed on '.
            ($mysql ? 'MySQL' : 'SQLite').
            ' with '.
            nested_member_connection().
            " member queues\n";
    } finally {
        await $db->close();
    }
}

// A chain holding a batch, which holds a chain: Laravel's ChainedBatch runs
// the batch and then the rest of the outer chain from its finally callback.
async function chain_with_nested_batch(
    NestedBatchFixture $queue,
): Awaitable<void> {
    $queue->reset();
    $batch = nested_batch($queue, 'inner', vec[
        nested_member('member'),
        vec[nested_member('branch head'), nested_member('branch tail')],
    ])
        ->then('nested.then')
        ->progress('nested.progress');
    await $queue->bus
        ->chain(vec[
            nested_origin('root head'),
            $batch,
            nested_origin('root tail'),
        ])
        ->dispatch();
    invariant(
        !await $queue->members->workOne(),
        'The batch waits for the root head to dispatch it',
    );
    await nested_work($queue->origin, 1, 'Run the root head');
    // Laravel's ChainedBatch job takes the batch's connection and queue.
    await nested_work($queue->members, 1, 'Run the chained batch job');
    invariant(
        !await $queue->origin->workOne(),
        'The root tail waits for the batch',
    );
    await nested_work($queue->members, 3, 'Run the batch jobs and branch');
    await nested_work($queue->origin, 1, 'Run the root tail');
    // Jobs queued together run in random-ID order on the database queue.
    $names = $queue->names();
    invariant(
        C\count($names) === 5 &&
            $names[0] === 'root head' &&
            $names[4] === 'root tail' &&
            Vec\sort(Vec\slice($names, 1, 3)) ===
                vec['branch head', 'branch tail', 'member'] &&
            (C\find_key($names, $name ==> $name === 'branch head') ?? 5) <
                (C\find_key($names, $name ==> $name === 'branch tail') ?? -1),
        'The chain runs around the batch, and the branch runs in order',
    );
    $batchIds = keyset[];
    foreach ($queue->calls as list($value, $attempt)) {
        $member = $value !== 'root head' && $value !== 'root tail';
        invariant(
            ($attempt->batchId() is nonnull) === $member &&
                $attempt->queue === ($member ? NESTED_MEMBERS : NESTED_ORIGIN),
            'Batch jobs carry the batch ID and run on the batch queue',
        );
        $id = $attempt->batchId();
        if ($id is nonnull) $batchIds[] = $id;
    }
    invariant(C\count($batchIds) === 1, 'One batch holds the member jobs');
    $finished = (await $queue->bus->findBatch(C\firstx($batchIds))) as nonnull;
    invariant(
        $finished->finished() &&
            $finished->totalJobs === 3 &&
            $finished->name === 'inner' &&
            C\count(
                Vec\filter(
                    $queue->callbacks,
                    $callback ==> $callback === 'progress:inner',
                ),
            ) ===
                3 &&
            C\contains($queue->callbacks, 'then:inner'),
        'The batch finishes and runs its progress and then callbacks',
    );
}

// Laravel's failure semantics: catch runs on the first failure, a batch that
// does not allow failures is cancelled (which marks it finished), and
// finally runs once every job has run; a retried job then finishes it.
async function nested_batch_failure(
    NestedBatchFixture $queue,
    bool $allowFailures,
): Awaitable<void> {
    $queue->reset();
    $queue->fail = keyset['fails'];
    $name = $allowFailures ? 'allowed' : 'strict';
    $batch = await nested_batch($queue, $name, vec[
        nested_member('first'),
        nested_member('fails'),
        nested_member('last'),
    ])
        ->allowFailures($allowFailures)
        ->then('nested.then')
        ->catch('nested.catch')
        ->finally('nested.finally')
        ->dispatch();
    $rejections = 0;
    for ($i = 0; $i < 3; $i++) {
        try {
            invariant(await $queue->members->workOne(), 'Run a batch job');
        } catch (\Illuminate\Queue\ManuallyFailedException $_) {
            $rejections++;
        }
    }
    $status = (await $batch->fresh()) as nonnull;
    invariant(
        Vec\sort($queue->names()) === vec['fails', 'first', 'last'] &&
            $rejections === 1 &&
            $status->failedJobs === 1 &&
            $status->pendingJobs === 1 &&
            $status->cancelled() === !$allowFailures &&
            $status->finished() === !$allowFailures &&
            $queue->callbacks ===
                vec[
                    'catch:'.$name.':Intentional nested batch failure',
                    'finally:'.$name,
                ],
        'A failed job runs catch once and finally after every job ran',
    );
    $queue->fail = keyset[];
    invariant(
        await $queue->members
            ->failedJobs()
            ->retry(C\firstx($status->failedJobIds)),
        'Retry the failed batch job on its own queue',
    );
    await nested_work($queue->members, 1, 'Run the retried job');
    $retried = (await $batch->fresh()) as nonnull;
    invariant(
        $retried->pendingJobs === 0 &&
            $retried->failedJobIds === vec[] &&
            $retried->finished() &&
            $queue->callbacks ===
                vec[
                    'catch:'.$name.':Intentional nested batch failure',
                    'finally:'.$name,
                    'then:'.$name,
                ],
        'The retried job finishes the batch and runs then once',
    );
}

// A job cancels its batch; later jobs see the cancellation, as Laravel jobs
// check $this->batch()->cancelled() themselves.
async function nested_batch_cancel_from_job(
    NestedBatchFixture $queue,
): Awaitable<void> {
    $queue->reset();
    $seen = new \HH\Lib\Ref<vec<bool>>(vec[]);
    $queue->effects['cancel'] = async (
        \Illuminate\Queue\Jobs\Job $attempt,
        string $_,
    ) ==> {
        $batch = (await $attempt->batch()) as nonnull;
        await $batch->cancel();
    };
    $queue->effects['after'] = async (
        \Illuminate\Queue\Jobs\Job $attempt,
        string $_,
    ) ==> {
        $seen->value[] = ((await $attempt->batch()) as nonnull)->cancelled();
    };
    $batch = await nested_batch($queue, 'cancelled', vec[
        vec[nested_member('cancel'), nested_member('after')],
    ])->dispatch();
    await nested_work($queue->members, 2, 'Run the cancelling batch');
    $status = (await $batch->fresh()) as nonnull;
    invariant(
        $seen->value === vec[true] &&
            $status->cancelled() &&
            $status->finished(),
        'A cancelled batch is visible to its later jobs and still finishes',
    );
}

// A batch job adds jobs to its own batch, and prepends a batch to the chain
// that runs after it.
async function nested_batch_growth(NestedBatchFixture $queue): Awaitable<void> {
    $queue->reset();
    $queue->effects['grow'] = async (
        \Illuminate\Queue\Jobs\Job $attempt,
        string $_,
    ) ==> {
        $batch = (await $attempt->batch()) as nonnull;
        await $batch->add(vec[nested_member('added')]);
    };
    $batch = await nested_batch($queue, 'growing', vec[nested_member('grow')])
        ->dispatch();
    await nested_work($queue->members, 2, 'Run the growing batch');
    $grown = (await $batch->fresh()) as nonnull;
    invariant(
        $queue->names() === vec['grow', 'added'] &&
            $grown->totalJobs === 2 &&
            $grown->finished(),
        'A job adds to its running batch before the batch finishes',
    );
    $queue->reset();
    $queue->effects['prepend'] = async (
        \Illuminate\Queue\Jobs\Job $attempt,
        string $_,
    ) ==> {
        $attempt->prependToChain(
            nested_batch($queue, 'prepended', vec[nested_member('prepended')]),
        );
    };
    await $queue->bus
        ->chain(vec[
            nested_origin('prepend'),
            nested_origin('after prepend'),
        ])
        ->dispatch();
    await nested_work($queue->origin, 1, 'Run the head');
    await nested_work(
        $queue->members,
        2,
        'Run the chained and prepended batch',
    );
    await nested_work($queue->origin, 1, 'Resume the chain');
    invariant(
        $queue->names() === vec['prepend', 'prepended', 'after prepend'],
        'A prepended batch runs before the rest of the chain',
    );
}

async function nested_batch_prune(
    \Illuminate\Database\Connection $db,
    NestedBatchFixture $queue,
): Awaitable<void> {
    $repository = new \Illuminate\Bus\DatabaseBatchRepository(
        new \Illuminate\Bus\BatchFactory($queue->origin->resolver()),
        $db,
        'job_batches',
    );
    $later = (new \DateTimeImmutable())->setTimestamp(\time() + 60);
    $pruned = await $repository->prune($later);
    $remaining = await $repository->get(100, null);
    invariant(
        $pruned >= 6 && C\every($remaining, $batch ==> !$batch->finished()),
        'Pruning removes finished batches older than the cutoff',
    );
}
