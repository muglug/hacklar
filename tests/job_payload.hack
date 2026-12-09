namespace Hacklar\Test;

use namespace App\Models;
use namespace HH\Lib\Vec;
use namespace Hacklar;

type JobPayloadFixture = shape(
    'optional' => ?Models\Users,
    'recipients' => vec<Models\Users>,
);

<<__EntryPoint>>
async function verify_job_payload(): Awaitable<void> {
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
        $first = (await Models\Users::find(1, $db)) as nonnull;
        $removed = (await Models\Users::find(2, $db)) as nonnull;
        $last = (await Models\Users::find(3, $db)) as nonnull;
        $model = Models\Users::jobModel();
        $required = $model->required();
        $optional = $model->optional();
        $many = $model->many();

        $job = new Hacklar\TypedJob('welcome', $required);
        $entry = $job->entry($first);
        invariant(
            $entry === shape('name' => 'welcome', 'payload' => '1'),
            'Only the typed model key is stored in the queue entry',
        );
        $composition = new Hacklar\JobPayload<JobPayloadFixture>(
            $value ==> shape(
                'optional' => $optional->encodeValue($value['optional']),
                'recipients' => $many->encodeValue($value['recipients']),
            ),
            async ($source, $wire) ==> {
                if (!($wire is dict<_, _>))
                    throw new \Illuminate\Queue\InvalidPayloadException(
                        'Expected a job object',
                    );
                return shape(
                    'optional' => await $optional->hydrateValue(
                        $source,
                        $wire['optional'] ?? null,
                    ),
                    'recipients' => await $many->hydrateValue(
                        $source,
                        $wire['recipients'] ?? null,
                    ),
                );
            },
        );
        $payload = $composition->encode(shape(
            'optional' => null,
            'recipients' => vec[$last, $removed, $first, $last],
        ));
        invariant(
            $payload === '{"optional":null,"recipients":[3,2,1,3]}',
            'Nested codecs use only references without nested JSON strings',
        );
        await Models\Users::query($db)->where(#id, 1)
            ->update(shape('name' => 'Fresh'));
        await Models\Users::query($db)->where(#id, 2)->delete();
        $fresh = await $required->hydrate($db, $entry['payload']);
        $decoded = await $composition->hydrate($db, $payload);
        invariant(
            $fresh->getAttribute(#name) === 'Fresh' &&
                $fresh->exists &&
                !$fresh->isDirty() &&
                $fresh->getConnection() === $db &&
                $decoded['optional'] is null &&
                Vec\map(
                    $decoded['recipients'],
                    $user ==> $user->getAttribute(#id),
                ) ===
                    vec[3, 1, 3],
            'Hydration reads fresh data and retains order and duplicate surviving keys',
        );
        $legacy = $model
            ->asRows(
                (Models\UsersRow $row) ==> $row['id'],
                $user ==> $user->toRow(),
            )
            ->required();
        $legacyRow = await $legacy->hydrate($db, $entry['payload']);
        invariant(
            $legacy->encode($first->toRow()) === $entry['payload'] &&
                $legacyRow === $fresh->toRow(),
            'The row adapter encodes existing shapes and projects restored models',
        );
        try {
            await $optional->hydrate($db, '2');
            invariant_violation('A present optional key still needs its row');
        } catch (Hacklar\JobModelMissing $missing) {
            invariant(
                $missing->model === 'users' && $missing->key === 2,
                'Typed missing reference',
            );
        }
        await expect_invalid_job_payload(async () ==> {
            await $required->hydrate($db, '{"unfinished"');
        });
        await expect_invalid_job_payload(async () ==> {
            await $many->hydrate($db, '[1,"1"]');
        });
        await expect_invalid_job_payload(async () ==> {
            await $many->hydrate($db, '{"id":1}');
        });
        await expect_invalid_job_payload(async () ==> {
            await $required->hydrate(
                $db,
                '{"id":1,"relations":["posts..author"]}',
            );
        });
        await expect_invalid_job_payload(async () ==> {
            await $many->hydrate($db, '{"ids":[1],"relations":[false]}');
        });
        await model_payload_primary($db, $required);
        await model_payload_key_contract($db);
        echo "Typed model payloads and fresh hydration passed\n";
    } finally {
        await $db->close();
    }
}

async function model_payload_primary(
    \Illuminate\Database\Connection $writer,
    Hacklar\JobPayload<Models\Users> $payload,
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
        $restored = await $payload->hydrate($db, '1');
        $collection = await Models\Users::jobModel()->many()
            ->hydrate($db, '[1,3,1]');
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

async function expect_invalid_job_payload(
    (function(): Awaitable<void>) $operation,
): Awaitable<void> {
    try {
        await $operation();
    } catch (\Illuminate\Queue\InvalidPayloadException $_) {
        return;
    }
    invariant_violation('Expected invalid job payload');
}

async function model_payload_key_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $link = shape('follower_id' => 1, 'followed_id' => 3);
    await Models\Follows::insert($link, $db);
    $composite = Models\Follows::jobModel()->required();
    $original = (await Models\Follows::find(1, 3, $db)) as nonnull;
    $found = await $composite->hydrate($db, '[1,3]');
    invariant(
        $composite->encode($original) === '[1,3]' && $found->toRow() === $link,
        'Composite keys preserve their order and types through JSON',
    );
    await expect_invalid_job_payload(async () ==> {
        await $composite->hydrate($db, '[1,3,9]');
    });

    await Models\Notes::insert(
        shape('id' => 7, 'body' => 'Composite primary key'),
        $db,
    );
    $mixed = shape('note_id' => 7, 'linked_type' => '001', 'linked_id' => 3);
    await Models\NoteLinks::insert($mixed, $db);
    $mixedKey = Models\NoteLinks::jobModel()->required();
    $mixedOriginal = (await Models\NoteLinks::find(7, '001', 3, $db))
        as nonnull;
    $mixedFound = await $mixedKey->hydrate($db, '[7,"001",3]');
    invariant(
        $mixedKey->encode($mixedOriginal) === '[7,"001",3]' &&
            $mixedFound->toRow() === $mixed,
        'Composite hydration uses generated integer and text keys in find order',
    );
    await expect_invalid_job_payload(async () ==> {
        await $mixedKey->hydrate($db, '[7,1,3]');
    });

    $secret = (new Models\Secrets($db))->setRawAttributes(dict[
        'secret_key' => '001',
        'contents' => 'stored contents',
    ]);
    $text = Models\Secrets::jobModel()->required();
    invariant(
        $text->encode($secret) === '"001"',
        'A generated text key preserves leading zeroes and excludes protected data',
    );
    await expect_invalid_job_payload(async () ==> {
        await $text->hydrate($db, '1');
    });
    await expect_invalid_job_payload(async () ==> {
        $invalid = (new Models\Secrets($db))->setAttribute(#secret_key, "\xff");
        $text->encode($invalid);
    });
    try {
        await $text->hydrate($db, '"001"');
        invariant_violation('Expected a missing record');
    } catch (Hacklar\JobModelMissing $missing) {
        invariant(
            $missing->key === '001',
            'Generated lookup gets the exact string key',
        );
    }

    $unavailable = (
        new Hacklar\JobModel<string, string>(
            'unavailable',
            $key ==> $key,
            $wire ==> $wire as string,
            async ($_source, $_key) ==> {
                throw new \DomainException('Storage is unavailable');
            },
        )
    )->required();
    try {
        await $unavailable->hydrate($db, '"record"');
        invariant_violation('Expected the loader error');
    } catch (\DomainException $failure) {
        invariant(
            $failure->getMessage() === 'Storage is unavailable',
            'Loader failures pass through without becoming missing or invalid payloads',
        );
    }
}
