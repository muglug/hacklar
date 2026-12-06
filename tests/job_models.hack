namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use namespace Hacklar;
use type HH\Lib\Ref;

final class ModelLookupUnavailable extends \RuntimeException {}
final class ModelInputRollback extends \RuntimeException {}

function worker_reference_model(
    (function(Hacklar\Executor, int): Awaitable<?Models\Users>) $lookup,
): Hacklar\JobModel<Models\Users, int> {
    return new Hacklar\JobModel(
        'users',
        $user ==> $user->getAttribute(#id),
        $key ==> $key as int,
        $lookup,
    );
}

<<__EntryPoint>>
async function job_model_queue_tests(): Awaitable<void> {
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $db = await (
        $mysql
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::connect(
                ':memory:',
            )
    );
    try {
        if ($mysql) {
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(160) NOT NULL, email VARCHAR(160) NOT NULL, bio TEXT, score INT NOT NULL DEFAULT 0)',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE lara_jobs (id CHAR(48) PRIMARY KEY, queue_name VARCHAR(100) NOT NULL, name VARCHAR(160) NOT NULL, payload TEXT NOT NULL, available BIGINT NOT NULL, attempts INTEGER NOT NULL, reserved INTEGER NOT NULL DEFAULT 0, queued_at BIGINT, failed_at BIGINT)',
            ));
        } else {
            await \Illuminate\Database\Migrations\Migrator::run(
                $db,
                \App\migrations(),
            );
        }
        await typed_model_worker_contract($db);
        if (!$mysql) {
            await typed_job_missing_provider_contract(
                $db,
                new Hacklar\JobQueue($db),
            );
        }
        echo
            "Queued model key hydration, retry and missing model handling passed\n";
    } finally {
        await $db->close();
    }
}

async function typed_model_worker_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobName = 'typed.users.refresh';
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'models');
    $unavailable = new Ref(false);
    $model = worker_reference_model(async ($executor, $id) ==> {
        if ($unavailable->value)
            throw new ModelLookupUnavailable('Database busy');
        return await Models\Users::find($executor, $id);
    });
    $job = new Hacklar\TypedJob($jobName, $model->required());
    $handled = new Ref<vec<(int, string)>>(vec[]);
    $middleware = new Ref<vec<string>>(vec[]);
    $reported = new Ref<vec<(string, string)>>(vec[]);
    $phases = new Ref<vec<string>>(vec[]);
    $jobs->observe($event ==> {
        if ($event['name'] === $jobName) $phases->value[] = $event['phase'];
    });
    $jobs->manageTyped(
        $job,
        async ($attempt, $user) ==> {
            $handled->value[] =
                tuple($attempt->number, $user->getAttribute(#name));
        },
        $_ ==> shape(
            'tries' => 2,
            'backoff' => vec[0],
            'fail_when_missing_models' => false,
        ),
        async ($_attempt, $user, $error) ==> {
            $reported->value[] =
                tuple($user->getAttribute(#name), \get_class($error));
        },
        vec[(
            Hacklar\JobAttempt $attempt,
            Models\Users $user,
            Hacklar\TypedJobHandler<Models\Users> $next,
        ) ==> {
            $middleware->value[] = $user->getAttribute(#name);
            return $next($attempt, $user);
        }],
    );

    $user = await created_worker_user($db, 85001, 'Original row');
    $id = await $job->push($jobs, $user);
    $stored = await $db->execute(
        Hacklar\Sql::raw('SELECT payload FROM lara_jobs WHERE id = ')
            ->then(Hacklar\Sql::value($id)),
    );
    invariant(
        ($stored['rows'][0]['payload'] ?? null) === '85001',
        'The persisted payload contains only the model key',
    );
    await Models\Users::query($db)->where(#id, $user->getAttribute(#id))
        ->update(shape('name' => 'Fresh row'));
    $unavailable->value = true;
    await expect_job_failure<ModelLookupUnavailable>($jobs);
    $status = await $jobs->status();
    invariant(
        $middleware->value === vec[] &&
            $reported->value === vec[] &&
            $status['ready'] === 1,
        'A transient lookup failure retries before any typed middleware or hook',
    );
    $unavailable->value = false;
    invariant(await $jobs->workOne(), 'Retry runs after the lookup recovers');
    invariant(
        $handled->value === vec[tuple(2, 'Fresh row')] &&
            $middleware->value === vec['Fresh row'],
        'Handler and middleware receive the model loaded on delivery',
    );

    await $db->transaction(async $tx ==> {
        $inside = await created_worker_user($tx, 85002, 'Uncommitted row');
        await $job->dispatchSync($jobs, $inside, $tx);
    });
    try {
        await $db->transaction(async $tx ==> {
            $rolledBack =
                await created_worker_user($tx, 85003, 'Rolled-back row');
            await $job->enqueue($jobs, $tx, $rolledBack, 0);
            throw new ModelInputRollback();
        });
    } catch (ModelInputRollback $_) {
    }
    $rolledBackDelivery = await $jobs->workOne();
    invariant(
        $handled->value ===
            vec[tuple(2, 'Fresh row'), tuple(1, 'Uncommitted row')] &&
            !$rolledBackDelivery,
        'Sync hydration uses the transaction and rolled-back enqueues disappear',
    );

    await $job->push($jobs, $user);
    await Models\Users::query($db)->where(#id, $user->getAttribute(#id))
        ->delete();
    invariant(
        await $jobs->workOne(),
        'An explicit opt-in consumes a missing model',
    );
    await $job->dispatchSync($jobs, $user);
    $failed = await $jobs->failed();
    $attempt = await $jobs->attempt($jobName, $job->input->encode($user));
    invariant(
        C\last($phases->value) === 'deleted' &&
            $failed === vec[] &&
            $reported->value === vec[] &&
            $attempt['status'] === Hacklar\JobAttemptStatus::DELETED,
        'Missing records are acknowledged in workers, dispatchSync, and test attempts',
    );

    await $jobs->push($jobName, '[]');
    await expect_job_failure<Hacklar\InvalidJobPayload>($jobs);
    invariant(
        ((await $jobs->failed())[0]['attempts'] ?? null) === 1 &&
            $reported->value === vec[],
        'A malformed key fails permanently without the typed failure hook',
    );

    $bad = await created_worker_user($db, 85004, 'Fail intentionally');
    $failing = new Hacklar\TypedJob('typed.users.failure', $model->required());
    $jobs->manageTyped(
        $failing,
        async ($_attempt, $input) ==> {
            await $input->update(shape('name' => 'Updated after failure'));
            throw new \DomainException('Expected job error');
        },
        $_ ==> shape('tries' => 1, 'fail_when_missing_models' => true),
        async ($_attempt, $input, $failure) ==> {
            $reported->value[] =
                tuple($input->getAttribute(#name), \get_class($failure));
        },
    );
    await $failing->push($jobs, $bad);
    await expect_job_failure<\DomainException>($jobs);
    await $failing->push($jobs, $user);
    await expect_job_failure<Hacklar\JobModelMissing>($jobs);
    $failed = await $jobs->failed();
    invariant(
        $reported->value ===
            vec[tuple('Updated after failure', nameof \DomainException)] &&
            C\count($failed) === 3,
        'The failure hook hydrates a valid job and is skipped for a missing model',
    );

    $sync = new Hacklar\JobQueue($db, null, null, Hacklar\ImmediateQueue::SYNC);
    $syncJob =
        new Hacklar\TypedJob($jobName, Models\Users::jobModel()->required());
    $sync->manageTyped(
        $syncJob,
        async ($_attempt, $input) ==> {
            $handled->value[] = tuple(1, $input->getAttribute(#name));
        },
        $_ ==> shape('fail_when_missing_models' => false),
    );
    await $syncJob->push($sync, $user);
    invariant(
        C\count($handled->value) === 2,
        'An inline queue skips missing input',
    );
    await $syncJob->push($sync, $bad);
    invariant(
        C\last($handled->value) === tuple(1, 'Updated after failure'),
        'Pushing to a synchronous queue reloads the model normally',
    );
}

async function created_worker_user(
    Hacklar\Executor $db,
    int $id,
    string $name,
): Awaitable<Models\Users> {
    return await Models\Users::create($db, shape(
        'id' => $id,
        'name' => $name,
        'email' => 'queued-model-'.(string)$id.'@example.test',
    ));
}

async function typed_job_missing_provider_contract(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    $user = await created_worker_user($db, 85101, 'Provider fixture');
    await $user->delete();
    $job = new Hacklar\TypedJob(
        'typed.provider.model',
        Models\Users::jobModel()->required(),
    );
    $jobs->manageTyped(
        $job,
        async ($_attempt, $_input) ==> {
            invariant_violation('A deleted model reached the job handler');
        },
        $_ ==> shape('fail_when_missing_models' => false),
    );
    $seen = new Ref<vec<string>>(vec[]);
    $jobs->register('typed.provider.observe', async $value ==> {
        $seen->value[] = $value;
    });
    $entry = (string $value) ==>
        shape('name' => 'typed.provider.observe', 'payload' => $value);
    $groups = $jobs->groups();
    $chain = await $groups->dispatch(
        Hacklar\JobGroupMode::CHAIN,
        vec[$job->entry($user), $entry('chain tail')],
        $entry('chain then'),
        null,
        shape(
            'catch' => vec[$entry('chain catch')],
            'finally' => vec[$entry('chain finally')],
        ),
    );
    invariant(await $jobs->workOne(), 'Consume the skipped chain');
    invariant(await $jobs->workOne(), 'Consume the chain final callback');
    $status = (await $groups->progress($chain)) as nonnull;
    invariant(
        $status['finished'] &&
            $status['failed'] === 0 &&
            $status['errors'] === 0 &&
            $seen->value === vec['chain finally'],
        'The chain stops without invoking its tail, success or failure callbacks',
    );
    $batch = await $groups->dispatch(
        Hacklar\JobGroupMode::BATCH,
        vec[$job->entry($user), $entry('batch sibling')],
        $entry('batch then'),
        null,
        shape(
            'catch' => vec[$entry('batch catch')],
            'finally' => vec[$entry('batch finally')],
        ),
    );
    for ($i = 0; $i < 4; $i++)
        invariant(
            await $jobs->workOne(),
            'Expected a member or batch callback',
        );
    $status = (await $groups->progress($batch)) as nonnull;
    invariant(
        $status['finished'] &&
            $status['completed'] === 2 &&
            $status['errors'] === 0 &&
            Vec\sort($seen->value) ===
                vec[
                    'batch finally',
                    'batch sibling',
                    'batch then',
                    'chain finally',
                ],
        'The batch counts the missing member and runs siblings, then and finally',
    );
}
