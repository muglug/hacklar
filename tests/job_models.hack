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

// A typed job of one user, through the given model codec, so a test can
// swap the lookup.
function user_codec(
    string $name,
    Hacklar\JobModel<Models\Users, int> $model,
): \HackCompat\Queue\JobCodec<Models\Users> {
    return new \HackCompat\Queue\JobCodec(
        $name,
        (Models\Users $user) ==> $model->encode($user),
        (\HackCompat\Queue\JobDecoder $decoder, mixed $data) ==>
            $model->decode($decoder->db, $data),
    );
}

// A job whose user may be deleted before it runs: the attribute deletes
// the job instead of failing it, as Laravel's deleteWhenMissingModels does.
<<\Illuminate\Queue\Attributes\DeleteWhenMissingModels>>
final class ProviderModelJob
    implements
        \Illuminate\Contracts\Queue\ShouldQueue,
        \HackCompat\Queue\Codable {
    use \Illuminate\Bus\Queueable;
    use \TestJobCodecs\Hacklar\Test\ProviderModelJobCodec;

    const string JOB = 'typed.provider.model';

    public function __construct(public Models\Users $user) {}
}

<<__EntryPoint>>
async function job_model_queue_tests(): Awaitable<void> {
    $mysql = \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    $db = await (
        $mysql
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    try {
        if ($mysql) {
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(160) NOT NULL, email VARCHAR(160) NOT NULL, bio TEXT, score INT NOT NULL DEFAULT 0)',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE posts (id BIGINT PRIMARY KEY, user_id BIGINT NOT NULL, title VARCHAR(200) NOT NULL, rating DOUBLE, metadata JSON)',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE notes (id BIGINT PRIMARY KEY, body VARCHAR(255) NOT NULL, subject_type VARCHAR(40), subject_id BIGINT)',
            ));
            await $db->execute(Hacklar\Sql::raw(
                'CREATE TEMPORARY TABLE follows (follower_id BIGINT NOT NULL, followed_id BIGINT NOT NULL, PRIMARY KEY (follower_id, followed_id))',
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
        await typed_model_relation_restoration($db);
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
        return await Models\Users::find($id, $executor);
    });
    $job = user_codec($jobName, $model);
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
            \Illuminate\Queue\Jobs\Job $attempt,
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
        ($stored['rows'][0]['payload'] ?? null) ===
            '{"commandName":"typed.users.refresh","command":85001}',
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
    $attempt = await $jobs->attempt($jobName, $job->payload($user));
    invariant(
        C\last($phases->value) === 'deleted' &&
            $failed === vec[] &&
            $reported->value === vec[] &&
            $attempt['status'] === Hacklar\JobAttemptStatus::DELETED,
        'Missing records are acknowledged in workers, dispatchSync, and test attempts',
    );

    await $jobs->push(
        $jobName,
        '{"commandName":"typed.users.refresh","command":[]}',
    );
    await expect_job_failure<\Illuminate\Queue\InvalidPayloadException>($jobs);
    invariant(
        ((await $jobs->failed())[0]['attempts'] ?? null) === 1 &&
            $reported->value === vec[],
        'A malformed key fails permanently without the typed failure hook',
    );

    $bad = await created_worker_user($db, 85004, 'Fail intentionally');
    $failing = user_codec('typed.users.failure', $model);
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
    $syncJob = user_codec($jobName, Models\Users::jobModel());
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

final class QueuedModelQueryProbe implements Hacklar\Executor {
    public int $queries = 0;

    public function __construct(private Hacklar\Executor $connection) {}

    public function dialect(): Hacklar\Dialect {
        return $this->connection->dialect();
    }

    public function execute(
        Hacklar\Sql $query,
    ): Awaitable<\HackCompat\QueryResult> {
        $this->queries++;
        return $this->connection->execute($query);
    }
}

async function typed_model_relation_restoration(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $owner = await created_worker_user($db, 85201, 'Queued author');
    $other = await created_worker_user($db, 85202, 'Second author');
    $removed = await created_worker_user($db, 85203, 'Removed author');
    $posts = Models\UsersRelations::posts;
    $top = Models\UsersRelations::topPost;
    $author = Models\PostsRelations::author;
    $following = Models\UsersRelations::following;
    $subject = Models\NotesRelations::subject;
    $post = await Models\Posts::create(
        shape(
            'id' => 85211,
            'user_id' => $owner->id,
            'title' => 'Queued title',
        ),
        $db,
    );
    await Models\Posts::insert(
        shape(
            'id' => 85212,
            'user_id' => $other->id,
            'title' => 'Other post',
        ),
        $db,
    );
    $note = await Models\Notes::create(
        shape(
            'id' => 85221,
            'body' => 'Queue morph subject',
            'subject_type' => 'post',
            'subject_id' => $post->id,
        ),
        $db,
    );

    $owner->setRelation($following, vec[$owner]);
    invariant(
        $owner->getQueueableRelations() === vec['following'],
        'Loaded relation identities stop following object cycles',
    );
    await $owner->unsetRelation($following)->load($posts->with($author), $top);
    await $other->load($posts->with($author));

    $factory = Models\Users::jobModel();
    $job = user_codec('typed.models.relations', $factory);
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'restored_relations');
    $observed = new Ref(false);
    $jobs->manageTyped($job, async ($_attempt, $user) ==> {
        $related = $user->getRelation($posts);
        invariant(
            $user->relationLoaded($top) &&
                $user->getRelation($top) is null &&
                C\count($related) === 1 &&
                $related[0]->title === 'Fresh title' &&
                $related[0]->getRelation($author)?->name === 'Fresh author',
            'A delivered job receives fresh nested relations and loaded nulls',
        );
        $observed->value = true;
    });
    $id = await $job->push($jobs, $owner);
    $stored = await $db->execute(
        Hacklar\Sql::raw('SELECT payload FROM lara_jobs WHERE id = ')
            ->then(Hacklar\Sql::value($id)),
    );
    invariant(
        ($stored['rows'][0]['payload'] ?? null) ===
            '{"commandName":"typed.models.relations","command":{"id":85201,"relations":["posts","posts.author","topPost"]}}' &&
            $factory->encode($owner, false) === 85201 &&
            $factory->encodeMany(vec[$owner], false) === vec[85201],
        'Queued identifiers retain loaded paths while omitting model data',
    );
    await $owner->update(shape('name' => 'Fresh author'));
    await $post->update(shape('title' => 'Fresh title'));
    invariant(
        await $jobs->workOne() && $observed->value,
        'Deliver the queued model',
    );

    await $removed->setRelation($posts, $owner->getRelation($posts))->delete();
    $payload = Hacklar\QueuedCommand::encodeJson(
        $factory->encodeMany(vec[$other, $removed, $owner, $other]),
    );
    invariant(
        $payload ===
            '{"ids":[85202,85203,85201,85202],"relations":["posts","posts.author"]}',
        'A collection identifier carries only paths loaded on every model',
    );
    $probe = new QueuedModelQueryProbe($db);
    $restored = await $factory->decodeMany(
        $probe,
        Hacklar\QueuedCommand::decodeJson($payload),
    );
    invariant(
        Vec\map($restored, $user ==> $user->id) === vec[85202, 85201, 85202] &&
            !$restored[1]->relationLoaded($top) &&
            $restored[1]->getRelation($posts)[0]->getRelation($author)
                ?->name ===
                'Fresh author' &&
            $probe->queries === 3,
        'Batched collections preserve order and duplicate survivors with nested encounters loaded once',
    );
    $probe->queries = 0;
    $empty = await $factory->decodeMany($probe, vec[]);
    invariant(
        $empty === vec[] && $probe->queries === 0,
        'Empty payloads skip querying',
    );

    await $note->load(
        $subject->morphWith(
            $target ==> $target is Models\NotesSubjectPost
                ? $target->relatedModel()
                : null,
            $author,
        ),
    );
    $morph = Models\Notes::jobModel();
    $reference = Hacklar\QueuedCommand::encodeJson($morph->encode($note));
    $fresh = await $morph->decode(
        $db,
        Hacklar\QueuedCommand::decodeJson($reference),
    );
    $target = $fresh->getRelation($subject);
    invariant(
        $reference ===
            '{"id":85221,"relations":["subject","subject.author"]}' &&
            $target is Models\NotesSubjectPost &&
            $target->relatedModel()->getRelation($author)?->name ===
                'Fresh author',
        'Polymorphic paths reload using the persisted discriminator',
    );

    await Models\Follows::insertMany(
        vec[
            shape('follower_id' => $owner->id, 'followed_id' => $other->id),
            shape('follower_id' => $other->id, 'followed_id' => $owner->id),
        ],
        $db,
    );
    $first = await Models\Follows::findOrFail($owner->id, $other->id, $db);
    $second = await Models\Follows::findOrFail($other->id, $owner->id, $db);
    $combined = Models\Follows::jobModel();
    $probe->queries = 0;
    $pairs = await $combined->decodeMany(
        $probe,
        $combined->encodeMany(vec[$second, $first, $second]),
    );
    invariant(
        Vec\map($pairs, $pair ==> $pair->follower_id) ===
            vec[85202, 85201, 85202] &&
            $probe->queries === 1,
        'Composite collection identifiers match exact pairs in one query',
    );
}

async function created_worker_user(
    Hacklar\Executor $db,
    int $id,
    string $name,
): Awaitable<Models\Users> {
    return await Models\Users::create(
        shape(
            'id' => $id,
            'name' => $name,
            'email' => 'queued-model-'.(string)$id.'@example.test',
        ),
        $db,
    );
}

async function typed_job_missing_provider_contract(
    \Illuminate\Database\Connection $db,
    Hacklar\JobQueue $jobs,
): Awaitable<void> {
    $user = await created_worker_user($db, 85101, 'Provider fixture');
    await $user->delete();
    // The job class's DeleteWhenMissingModels attribute gives the policy.
    $jobs->manageTyped(
        ProviderModelJob::jobCodec(),
        async ($_attempt, $_input) ==> {
            invariant_violation('A deleted model reached the job handler');
        },
    );
    $bus = bind_test_batches($db, $jobs);
    $seen = new Ref<vec<string>>(vec[]);
    $jobs->register('typed.provider.observe', async $value ==> {
        $seen->value[] = $value;
    });
    \HackCompat\Bus\BatchCallbacks::registerChainCatch(
        'test.missing-chain-catch',
        async $_ ==> {
            $seen->value[] = 'chain catch';
        },
    );
    foreach (vec['then', 'catch', 'finally'] as $kind)
        \HackCompat\Bus\BatchCallbacks::register(
            'test.missing-batch-'.$kind,
            async ($_batch, $_failure) ==> {
                $seen->value[] = 'batch '.$kind;
            },
        );
    $observe = (string $value) ==>
        test_command('typed.provider.observe', $value);
    await $bus->chain(vec[
        (new ProviderModelJob($user))->toQueuedCommand(),
        $observe('chain tail'),
    ])
        ->catch('test.missing-chain-catch')
        ->dispatch();
    invariant(await $jobs->workOne(), 'Consume the skipped chain head');
    invariant(!await $jobs->workOne(), 'The chain tail is never queued');
    invariant(
        $seen->value === vec[],
        'The chain stops without invoking its tail or catch callback',
    );
    $batch = await $bus->batch(vec[
        (new ProviderModelJob($user))->toQueuedCommand(),
        $observe('batch sibling'),
    ])
        ->then('test.missing-batch-then')
        ->catch('test.missing-batch-catch')
        ->finally('test.missing-batch-finally')
        ->dispatch();
    for ($i = 0; $i < 2; $i++)
        invariant(await $jobs->workOne(), 'Expected a batch job');
    $status = (await $batch->fresh()) as nonnull;
    invariant(
        $status->finished() &&
            $status->pendingJobs === 0 &&
            $status->failedJobs === 0 &&
            Vec\sort($seen->value) ===
                vec['batch finally', 'batch sibling', 'batch then'],
        'The batch counts the missing job and runs siblings, then and finally',
    );
}
