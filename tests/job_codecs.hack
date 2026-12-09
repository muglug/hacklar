namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\{Str, Vec};
use namespace Hacklar;
use type HackCompat\Queue\{Codable, JobCodec};
use type Illuminate\Contracts\Queue\{ShouldBeEncrypted, ShouldQueue};
use type Illuminate\Queue\InvalidPayloadException;

/**
 * Generated job codecs (bin/job-codecs): every allowed parameter type
 * round-trips through the queued payload, defaults fill fields an older
 * payload lacks, models are stored as keys and restored fresh (missing
 * ones fail the job, or delete it with DeleteWhenMissingModels), encrypted
 * jobs seal their command, and malformed or mistyped payloads throw
 * InvalidPayloadException. The generator's errors for disallowed types are
 * checked by `bin/job-codecs --errors tests/invalid-job-codecs`.
 */
enum CodecStatus: string {
    Active = 'active';
    Paused = 'paused';
}

enum CodecLevel: int {
    Low = 1;
    High = 2;
}

type CodecOptions = shape(
    'label' => string,
    ?'limit' => int,
    'owner' => ?Models\Users,
);

final class CodecMoney implements Codable {
    use \TestJobCodecs\Hacklar\Test\CodecMoneyCodec;

    public function __construct(
        public int $cents,
        public string $currency = 'USD',
    ) {}
}

final class CodecEveryTypeJob implements ShouldQueue, Codable {
    use \Illuminate\Bus\Queueable;
    use \TestJobCodecs\Hacklar\Test\CodecEveryTypeJobCodec;

    public function __construct(
        public int $count,
        public string $name,
        public float $ratio,
        public bool $flag,
        public num $amount,
        public arraykey $key,
        public ?string $note,
        public vec<int> $ids,
        public dict<string, float> $weights,
        public dict<int, vec<string>> $groups,
        public keyset<string> $tags,
        public keyset<CodecStatus> $statuses,
        public dict<CodecLevel, string> $levels,
        public (int, string) $pair,
        public CodecOptions $options,
        public CodecStatus $status,
        public ?CodecLevel $level,
        public CodecMoney $price,
        public vec<CodecMoney> $prices,
        public dict<string, CodecMoney> $pricesByRegion,
        public ?CodecMoney $refund,
        public Models\Users $user,
        public ?Models\Users $reviewer,
        public vec<Models\Users> $recipients,
        private int $priority = 5,
        protected vec<string> $labels = vec[],
        public CodecStatus $fallback = CodecStatus::Paused,
    ) {}

    public function priority(): int {
        return $this->priority;
    }

    public function labels(): vec<string> {
        return $this->labels;
    }
}

<<\Illuminate\Queue\Attributes\DeleteWhenMissingModels>>
final class CodecDeletableJob implements ShouldQueue, Codable {
    use \TestJobCodecs\Hacklar\Test\CodecDeletableJobCodec;

    public function __construct(public Models\Users $user) {}
}

final class CodecSecretJob implements ShouldQueue, ShouldBeEncrypted, Codable {
    use \Illuminate\Bus\Queueable;
    use \TestJobCodecs\Hacklar\Test\CodecSecretJobCodec;

    public function __construct(public string $secret) {}
}

// A driver queue that records the payloads it accepts.
final class CodecCapturingQueue extends \Illuminate\Queue\Queue {
    public vec<(string, string)> $published = vec[];

    public function outbox(): Hacklar\QueueOutbox {
        return (new \Illuminate\Queue\NullQueue())->outbox();
    }

    <<__Override>>
    public function newJob(
        Hacklar\QueueJob $_reserved,
        string $_name,
        string $_queue,
        string $_connection,
        ?Hacklar\QueuedCommand $_command,
        ?Hacklar\JobPolicy $_policy,
    ): \Illuminate\Queue\Jobs\Job {
        throw new \LogicException('The test queue holds no jobs');
    }

    public async function publish(
        string $_id,
        string $name,
        string $payload,
        int $_at,
    ): Awaitable<void> {
        $this->published[] = tuple($name, $payload);
    }

    public async function claim(): Awaitable<?Hacklar\QueueJob> {
        return null;
    }

    public async function finish(
        Hacklar\QueueJob $_job,
        ?int $_resumeAt,
    ): Awaitable<void> {}

    public async function status(): Awaitable<Hacklar\QueueStatus> {
        return
            shape('ready' => 0, 'delayed' => 0, 'reserved' => 0, 'failed' => 0);
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        return vec[];
    }

    public async function retry(string $_id): Awaitable<bool> {
        return false;
    }
}

<<__EntryPoint>>
async function verify_job_codecs(): Awaitable<void> {
    $db =
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        await Models\Users::insertMany(
            vec[
                shape(
                    'id' => 1,
                    'name' => 'Original',
                    'email' => 'original@example.org',
                ),
                shape(
                    'id' => 2,
                    'name' => 'Deleted',
                    'email' => 'deleted@example.org',
                ),
                shape(
                    'id' => 3,
                    'name' => 'Other',
                    'email' => 'other@example.org',
                ),
            ],
            $db,
        );
        await codec_round_trip($db);
        await codec_defaults($db);
        await codec_rejects_bad_payloads($db);
        await codec_models($db);
        await codec_queue($db);
        await codec_encryption($db);
        await codec_envelope($db);
        await codec_queued_artisan_command($db);
        await model_payloads($db);
        echo "Generated job codecs passed\n";
    } finally {
        await $db->close();
    }
}

async function every_type_job(
    \Illuminate\Database\Connection $db,
): Awaitable<CodecEveryTypeJob> {
    $first = (await Models\Users::find(1, $db)) as nonnull;
    $other = (await Models\Users::find(3, $db)) as nonnull;
    return new CodecEveryTypeJob(
        7,
        'Résumé "quoted" \\ name',
        2.0,
        true,
        1.5,
        'key',
        null,
        vec[3, 1, 3],
        dict['a' => 0.5, '1' => 1.0],
        dict[0 => vec['x'], 4 => vec[]],
        keyset['red', 'blue'],
        keyset[CodecStatus::Active],
        dict[CodecLevel::High => 'high', CodecLevel::Low => 'low'],
        tuple(9, 'nine'),
        shape('label' => 'opts', 'limit' => 3, 'owner' => $other),
        CodecStatus::Active,
        CodecLevel::Low,
        new CodecMoney(250, 'EUR'),
        vec[new CodecMoney(1), new CodecMoney(2, 'GBP')],
        dict['uk' => new CodecMoney(3, 'GBP')],
        null,
        $first,
        null,
        vec[$other, $first],
        8,
        vec['urgent'],
        CodecStatus::Active,
    );
}

async function codec_round_trip(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $codec = CodecEveryTypeJob::jobCodec();
    $job = await every_type_job($db);
    $data = $job->toJobData();
    invariant(
        ($data['user'] ?? null) === 1 &&
            ($data['reviewer'] ?? null) is null &&
            ($data['recipients'] ?? null) === vec[3, 1] &&
            ($data['price'] ?? null) ===
                dict['cents' => 250, 'currency' => 'EUR'] &&
            ($data['pair'] ?? null) === vec[9, 'nine'] &&
            ($data['status'] ?? null) === 'active' &&
            ($data['priority'] ?? null) === 8 &&
            ((($data['options'] ?? null) as dict<_, _>)['owner'] ?? null) === 3,
        'Models are stored as keys and value objects as their own fields',
    );
    $payload = $codec->payload($job);
    invariant(
        Str\starts_with(
            $payload,
            '{"commandName":"Hacklar\\\\Test\\\\CodecEveryTypeJob","command":{"count":7,',
        ) &&
            $codec->name === nameof CodecEveryTypeJob,
        'The payload is Laravel\'s command data with the typed JSON as the command',
    );
    $back = await $codec->decode($db, $payload);
    invariant(
        $back->count === 7 &&
            $back->name === $job->name &&
            $back->ratio === 2.0 &&
            $back->flag &&
            $back->amount === 1.5 &&
            $back->key === 'key' &&
            $back->note is null &&
            $back->ids === vec[3, 1, 3] &&
            $back->weights === dict['a' => 0.5, '1' => 1.0] &&
            $back->groups === dict[0 => vec['x'], 4 => vec[]] &&
            $back->tags === keyset['red', 'blue'] &&
            $back->statuses === keyset[CodecStatus::Active] &&
            $back->levels ===
                dict[CodecLevel::High => 'high', CodecLevel::Low => 'low'] &&
            $back->pair === tuple(9, 'nine') &&
            $back->options['label'] === 'opts' &&
            Shapes::idx($back->options, 'limit') === 3 &&
            $back->options['owner']?->name === 'Other' &&
            $back->status === CodecStatus::Active &&
            $back->level === CodecLevel::Low &&
            $back->price->cents === 250 &&
            $back->price->currency === 'EUR' &&
            Vec\map($back->prices, $p ==> $p->currency) === vec['USD', 'GBP'] &&
            ($back->pricesByRegion['uk'] ?? null)?->currency === 'GBP' &&
            $back->refund is null &&
            $back->user->name === 'Original' &&
            $back->user->exists &&
            $back->reviewer is null &&
            Vec\map($back->recipients, $u ==> $u->id) === vec[3, 1] &&
            $back->priority() === 8 &&
            $back->labels() === vec['urgent'] &&
            $back->fallback === CodecStatus::Active,
        'Every allowed parameter type round-trips through the payload',
    );

    // The envelope's data holds the typed JSON as an object.
    $data = JobCodec::envelopeData($payload);
    invariant(
        $data is dict<_, _> &&
            \Illuminate\Queue\Jobs\JobName::resolveClassName(
                $codec->name,
                dict['data' => $data],
            ) ===
                nameof CodecEveryTypeJob &&
            JobCodec::envelopeData('{"name":"x"}') === '{"name":"x"}',
        'A codec payload sits in the envelope data as Laravel\'s command data',
    );
    $back = await $codec->decode($db, Hacklar\QueuedCommand::encodeJson($data));
    invariant(
        $back->ratio === 2.0 && ($back->weights['1'] ?? null) === 1.0,
        'A payload re-encoded from the envelope still decodes',
    );

    $job->onQueue('codecs')->onConnection('database');
    $job->delay(30);
    $command = $job->toQueuedCommand();
    invariant(
        $command->entry['name'] === nameof CodecEveryTypeJob &&
            $command->entry['payload'] === $payload &&
            ($command->entry['delay'] ?? null) === 30 &&
            $command->queue === 'codecs' &&
            $command->connection === 'database',
        'The generated toQueuedCommand carries the job options',
    );
}

async function codec_defaults(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $codec = CodecEveryTypeJob::jobCodec();
    $data = (await every_type_job($db))->toJobData();
    unset($data['priority']);
    unset($data['labels']);
    unset($data['fallback']);
    $data['price'] = dict['cents' => 99];
    $data['options'] = dict['label' => 'bare', 'owner' => null];
    $back = await $codec->decodeData($db, $data);
    invariant(
        $back->priority() === 5 &&
            $back->labels() === vec[] &&
            $back->fallback === CodecStatus::Paused &&
            $back->price->currency === 'USD' &&
            !Shapes::keyExists($back->options, 'limit') &&
            $back->options['owner'] is null,
        'Missing optional fields take the constructor defaults',
    );
    $data['extra'] = 'ignored';
    $back = await $codec->decodeData($db, $data);
    invariant($back->count === 7, 'Unknown fields are ignored');
}

async function codec_rejects_bad_payloads(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $codec = CodecEveryTypeJob::jobCodec();
    $data = (await every_type_job($db))->toJobData();
    $cases = dict[
        'count' => '7',
        'ratio' => 'x',
        'flag' => 1,
        'note' => 5,
        'ids' => dict['a' => 1],
        'groups' => dict['x' => vec[]],
        'tags' => 'red',
        'statuses' => vec['unknown'],
        'levels' => dict['9' => 'none'],
        'pair' => vec[9],
        'options' => dict['label' => 'no owner'],
        'status' => 'gone',
        'price' => dict['cents' => '1'],
        'prices' => vec[5],
        'user' => 'one',
        'recipients' => dict['ids' => 'x'],
    ];
    foreach ($cases as $field => $value) {
        $bad = $data;
        $bad[$field] = $value;
        await expect_invalid_job_payload(async () ==> {
            await $codec->decodeData($db, $bad);
        });
    }
    $missing = $data;
    unset($missing['name']);
    await expect_invalid_job_payload(async () ==> {
        await $codec->decodeData($db, $missing);
    });
    foreach (
        vec[
            '{"unfinished"',
            '[]',
            '{"command":{}}',
            '{"commandName":"Other","command":{}}',
            '{"commandName":"Hacklar\\\\Test\\\\CodecEveryTypeJob"}',
            '{"commandName":"Hacklar\\\\Test\\\\CodecEveryTypeJob","command":"O:8:\\"stdClass\\":0:{}"}',
        ] as $payload
    )
        await expect_invalid_job_payload(async () ==> {
            await $codec->decode($db, $payload);
        });
    try {
        await $codec->decodeData($db, dict['count' => 'x']);
        invariant_violation('Expected a type error');
    } catch (InvalidPayloadException $error) {
        invariant(
            Str\contains($error->getMessage(), 'CodecEveryTypeJob.count'),
            'The error names the field',
        );
    }
}

async function codec_models(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $codec = CodecEveryTypeJob::jobCodec();
    $job = await every_type_job($db);
    $removed = (await Models\Users::find(2, $db)) as nonnull;
    $job->recipients = vec[$removed, $job->user];
    $job->reviewer = $removed;
    $payload = $codec->payload($job);
    await Models\Users::query($db)->where(#id, 1)
        ->update(shape('name' => 'Fresh'));
    $job->reviewer = null;
    $kept = $codec->payload($job);
    await Models\Users::query($db)->where(#id, 2)->delete();
    $back = await $codec->decode($db, $kept);
    invariant(
        $back->user->name === 'Fresh' &&
            Vec\map($back->recipients, $u ==> $u->id) === vec[1],
        'Models restore fresh and missing collection members are dropped',
    );
    try {
        await $codec->decode($db, $payload);
        invariant_violation('A missing model fails decoding');
    } catch (Hacklar\JobModelMissing $missing) {
        invariant(
            $missing->model === 'users' && $missing->key === 2,
            'The missing model is named with its key',
        );
    }
}

async function codec_queue(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $jobs = new Hacklar\JobQueue($db, null, null, null, 'codecs');
    $handled = new \HH\Lib\Ref<vec<string>>(vec[]);
    $deletable = CodecDeletableJob::jobCodec();
    $every = CodecEveryTypeJob::jobCodec();
    $jobs->manageTyped($deletable, async ($_attempt, $job) ==> {
        $handled->value[] = 'deletable '.$job->user->name;
    });
    $jobs->manageTyped($every, async ($_attempt, $job) ==> {
        $handled->value[] = 'every '.$job->user->name;
    });
    $present = (await Models\Users::find(1, $db)) as nonnull;
    $gone = new Models\Users(
        $db,
        shape('id' => 99, 'name' => 'Gone', 'email' => 'gone@example.org'),
    );
    $ran = await $jobs->attempt(
        $deletable->name,
        $deletable->payload(new CodecDeletableJob($present)),
    );
    $deleted = await $jobs->attempt(
        $deletable->name,
        $deletable->payload(new CodecDeletableJob($gone)),
    );
    $job = await every_type_job($db);
    $job->user = $gone;
    $failed = await $jobs->attempt($every->name, $every->payload($job));
    $malformed = await $jobs->attempt($every->name, '{"commandName":1}');
    invariant(
        $ran['status'] === Hacklar\JobAttemptStatus::SUCCEEDED &&
            $deleted['status'] === Hacklar\JobAttemptStatus::DELETED &&
            $failed['status'] === Hacklar\JobAttemptStatus::FAILED &&
            $malformed['status'] === Hacklar\JobAttemptStatus::FAILED &&
            $handled->value === vec['deletable Fresh'],
        'Missing models fail a job, or delete it with DeleteWhenMissingModels',
    );
    await $deletable->push($jobs, new CodecDeletableJob($present));
    invariant(
        await $jobs->workOne() &&
            $handled->value === vec['deletable Fresh', 'deletable Fresh'],
        'A worker decodes the pushed job',
    );
}

async function codec_encryption(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $container = \Illuminate\Container\Container::getInstance();
    $container->instance<\Illuminate\Encryption\Encrypter>(
        new \Illuminate\Encryption\Encrypter(
            \Illuminate\Encryption\Encrypter::generateKey(
                Hacklar\Cipher::AES256CBC,
            ),
            Hacklar\Cipher::AES256CBC,
        ),
    );
    $codec = CodecSecretJob::jobCodec();
    $payload = $codec->payload(new CodecSecretJob('hunter2'));
    $back = await $codec->decode($db, $payload);
    invariant(
        !Str\contains($payload, 'hunter2') &&
            Str\contains($payload, '"commandName":') &&
            $back->secret === 'hunter2',
        'An encrypted job seals its command and opens it to decode',
    );
    await expect_invalid_job_payload(async () ==> {
        await $codec->decode(
            $db,
            '{"commandName":"Hacklar\\\\Test\\\\CodecSecretJob","command":{"secret":"plain"}}',
        );
    });
}

async function codec_envelope(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $envelopes = new \HH\Lib\Ref<vec<dict<string, mixed>>>(vec[]);
    \Illuminate\Queue\Queue::createPayloadUsing(
        ($_connection, $_queue, $payload) ==> {
            $envelopes->value[] = $payload;
            return dict[];
        },
    );
    try {
        $queue = new CodecCapturingQueue();
        $job = new CodecDeletableJob(
            (await Models\Users::find(1, $db)) as nonnull,
        );
        await $queue->push(CodecDeletableJob::jobCodec()->command($job));
    } finally {
        \Illuminate\Queue\Queue::createPayloadUsing(null);
    }
    $envelope = $envelopes->value[0] ?? dict[];
    $published = $queue->published[0] ?? tuple('', '');
    $decoded = await CodecDeletableJob::jobCodec()->decode($db, $published[1]);
    invariant(
        ($envelope['displayName'] ?? null) === nameof CodecDeletableJob &&
            ($envelope['job'] ?? null) === nameof CodecDeletableJob &&
            ($envelope['data'] ?? null) ===
                dict[
                    'commandName' => nameof CodecDeletableJob,
                    'command' => dict['user' => 1],
                ] &&
            $published[0] === nameof CodecDeletableJob &&
            $decoded->user->id === 1,
        'Laravel\'s envelope holds the typed JSON in data and the worker decodes the published payload',
    );
}

async function codec_queued_artisan_command(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $codec = \Illuminate\Foundation\Console\QueuedCommand::jobCodec();
    $command = new \Illuminate\Foundation\Console\QueuedCommand(
        vec['mail:send', '--queue=high'],
    );
    $back = await $codec->decode($db, $codec->payload($command));
    invariant(
        $codec->name === 'illuminate.queued-command' &&
            $command->toQueuedCommand()->entry['name'] ===
                'illuminate.queued-command' &&
            $back->displayName() === 'mail:send',
        'The queued Artisan command uses its generated codec under its job name',
    );
    await expect_invalid_job_payload(async () ==> {
        await $codec->decode(
            $db,
            '{"commandName":"Illuminate\\\\Foundation\\\\Console\\\\QueuedCommand","command":{"data":[1]}}',
        );
    });
}

async function expect_invalid_job_payload(
    (function(): Awaitable<void>) $operation,
): Awaitable<void> {
    try {
        await $operation();
    } catch (InvalidPayloadException $_) {
        return;
    }
    invariant_violation('Expected invalid job payload');
}

function json(mixed $value): string {
    return Hacklar\QueuedCommand::encodeJson($value);
}

function unjson(string $json): mixed {
    return Hacklar\QueuedCommand::decodeJson($json);
}

// The model identifiers the generated codecs store, through jobModel().
async function model_payloads(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    await Models\Users::insert(
        shape(
            'id' => 2,
            'name' => 'Restored',
            'email' => 'deleted@example.org',
        ),
        $db,
    );
    $model = Models\Users::jobModel();
    $first = (await Models\Users::find(1, $db)) as nonnull;
    invariant(
        json($model->encode($first)) === '1' &&
            json($model->encodeMany(vec[$first, $first])) === '[1,1]',
        'Only the typed model key is stored',
    );
    $legacy = $model->asRows(
        (Models\UsersRow $row) ==> $row['id'],
        $user ==> $user->toRow(),
    );
    $legacyRow = await $legacy->decode($db, 1);
    invariant(
        $legacy->encode($first->toRow()) === 1 &&
            $legacyRow === $first->toRow(),
        'The row adapter encodes existing shapes and projects restored models',
    );
    await expect_invalid_job_payload(async () ==> {
        await $model->decodeMany($db, unjson('[1,"1"]'));
    });
    await expect_invalid_job_payload(async () ==> {
        await $model->decodeMany($db, unjson('{"id":1}'));
    });
    await expect_invalid_job_payload(async () ==> {
        await $model->decode(
            $db,
            unjson('{"id":1,"relations":["posts..author"]}'),
        );
    });
    await expect_invalid_job_payload(async () ==> {
        await $model->decodeMany(
            $db,
            unjson('{"ids":[1],"relations":[false]}'),
        );
    });
    await model_payload_primary($db);
    await model_payload_key_contract($db);
}

async function model_payload_primary(
    \Illuminate\Database\Connection $writer,
): Awaitable<void> {
    $reader =
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $reader,
            \App\migrations(),
        );
        await Models\Users::insert(
            shape(
                'id' => 1,
                'name' => 'Stale',
                'email' => 'replica@example.org',
            ),
            $reader,
        );
        $db = new Hacklar\ReadWriteConnection($writer, $reader, false);
        $replicated = (await Models\Users::find(1, $db)) as nonnull;
        $restored = await Models\Users::jobModel()->decode($db, 1);
        $collection =
            await Models\Users::jobModel()->decodeMany($db, vec[1, 3, 1]);
        invariant(
            $replicated->getAttribute(#name) === 'Stale' &&
                $restored->getAttribute(#name) === 'Fresh' &&
                $restored->getConnection() === $db &&
                Vec\map($collection, $user ==> $user->name) ===
                    vec['Fresh', 'Other', 'Fresh'],
            'Queued models and collections restore from the primary with the supplied connection',
        );
    } finally {
        await $reader->close();
    }
}

async function model_payload_key_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $link = shape('follower_id' => 1, 'followed_id' => 3);
    await Models\Follows::insert($link, $db);
    $composite = Models\Follows::jobModel();
    $original = (await Models\Follows::find(1, 3, $db)) as nonnull;
    $found = await $composite->decode($db, unjson('[1,3]'));
    invariant(
        json($composite->encode($original)) === '[1,3]' &&
            $found->toRow() === $link,
        'Composite keys preserve their order and types through JSON',
    );
    await expect_invalid_job_payload(async () ==> {
        await $composite->decode($db, unjson('[1,3,9]'));
    });

    await Models\Notes::insert(
        shape('id' => 7, 'body' => 'Composite primary key'),
        $db,
    );
    $mixed = shape('note_id' => 7, 'linked_type' => '001', 'linked_id' => 3);
    await Models\NoteLinks::insert($mixed, $db);
    $mixedKey = Models\NoteLinks::jobModel();
    $mixedOriginal = (await Models\NoteLinks::find(7, '001', 3, $db))
        as nonnull;
    $mixedFound = await $mixedKey->decode($db, unjson('[7,"001",3]'));
    invariant(
        json($mixedKey->encode($mixedOriginal)) === '[7,"001",3]' &&
            $mixedFound->toRow() === $mixed,
        'Composite hydration uses generated integer and text keys in find order',
    );
    await expect_invalid_job_payload(async () ==> {
        await $mixedKey->decode($db, unjson('[7,1,3]'));
    });

    $secret = (new Models\Secrets($db))->setRawAttributes(dict[
        'secret_key' => '001',
        'contents' => 'stored contents',
    ]);
    $text = Models\Secrets::jobModel();
    invariant(
        json($text->encode($secret)) === '"001"',
        'A generated text key preserves leading zeroes and excludes protected data',
    );
    await expect_invalid_job_payload(async () ==> {
        await $text->decode($db, 1);
    });
    await expect_invalid_job_payload(async () ==> {
        $invalid = (new Models\Secrets($db))->setAttribute(#secret_key, "\xff");
        json($text->encode($invalid));
    });
    try {
        await $text->decode($db, '001');
        invariant_violation('Expected a missing record');
    } catch (Hacklar\JobModelMissing $missing) {
        invariant(
            $missing->key === '001',
            'Generated lookup gets the exact string key',
        );
    }

    $unavailable = new Hacklar\JobModel<string, string>(
        'unavailable',
        $key ==> $key,
        $wire ==> $wire as string,
        async ($_source, $_key) ==> {
            throw new \DomainException('Storage is unavailable');
        },
    );
    try {
        await $unavailable->decode($db, 'record');
        invariant_violation('Expected the loader error');
    } catch (\DomainException $failure) {
        invariant(
            $failure->getMessage() === 'Storage is unavailable',
            'Loader failures pass through without becoming missing or invalid payloads',
        );
    }
}
