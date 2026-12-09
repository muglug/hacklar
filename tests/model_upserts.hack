namespace Hacklar\Test;

use namespace App\Models;
use namespace Hacklar;
use namespace HH\Lib\Str;

final class BatchClockRecord extends Models\SoftDeleteRecord {
    public int $clockReads = 0;

    <<__Override>>
    public function freshTimestamp(): \DateTimeImmutable {
        $this->clockReads++;
        return new \DateTimeImmutable('2024-01-01T00:00:00Z');
    }
}

<<__EntryPoint>>
async function model_upsert_tests(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    try {
        await upsert_conflict_targets($db);
        await upsert_optional_timestamps($db);
        echo "Eloquent batch upsert and conflict targets passed\n";
    } finally {
        await $db->close();
    }
}

async function upsert_conflict_targets(Hacklar\Executor $db): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE users (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL, email VARCHAR(255) NOT NULL UNIQUE, bio TEXT, score INTEGER NOT NULL DEFAULT 0, UNIQUE (name, score))',
    ));
    $email = vec[Models\UsersFields::email];
    $emailUpdate = vec[Models\UsersFields::email];
    $empty = await Models\Users::upsertMany(vec[], vec[], null, $db);
    $emptyQuery = await Models\Users::query($db)->upsert(vec[], vec[]);
    $added = await Models\Users::upsertMany(
        vec[
            shape(
                'id' => 1,
                'name' => 'One',
                'email' => 'one@example.test',
                'score' => 10,
            ),
            shape(
                'id' => 2,
                'name' => 'Two',
                'email' => 'two@example.test',
                'score' => 20,
            ),
        ],
        $email,
        vec[],
        $db,
    );
    invariant(
        $empty === 0 && $emptyQuery === 0 && $added === 2,
        'An empty batch is a no-op and an empty update list inserts new rows',
    );

    $changed = await Models\Users::query($db)->where(#id, 99)
        ->upsert(
            vec[
                shape(
                    'id' => 99,
                    'name' => "Changed's name",
                    'email' => 'one@example.test',
                    'score' => 11,
                    'bio' => "Typed value's punctuation, intact",
                ),
                shape(
                    'id' => 3,
                    'email' => 'three@example.test',
                    'name' => 'Three',
                    'bio' => null,
                    'score' => 30,
                ),
            ],
            $email,
        );
    $row = await Models\Users::query($db)->findOrFail(1);
    $inserted = await Models\Users::query($db)->findOrFail(3);
    invariant(
        $changed > 0 &&
            $row->name === "Changed's name" &&
            $row->bio === "Typed value's punctuation, intact" &&
            $row->score === 11 &&
            $inserted->name === 'Three' &&
            $inserted->bio is null,
        'The default conflict update uses the supplied writable fields without applying builder predicates',
    );

    $otherIndex = shape(
        'id' => 99,
        'name' => "Changed's name",
        'email' => 'alternate@example.test',
        'score' => 11,
    );
    try {
        $affected = await Models\Users::query($db)
            ->upsert(vec[$otherIndex], $email, $emailUpdate);
        invariant(
            $db->dialect() === Hacklar\Dialect::MYSQL && $affected > 0,
            'MySQL resolves the collision using the actual composite unique index',
        );
    } catch (\PDOException $error) {
        invariant(
            $db->dialect() === Hacklar\Dialect::SQLITE &&
                Str\contains($error->getMessage(), 'UNIQUE constraint failed'),
            'A SQLite conflict on a different unique index is rejected',
        );
    }
    $row = await Models\Users::query($db)->findOrFail(1);
    invariant(
        $row->email ===
            (
                $db->dialect() === Hacklar\Dialect::SQLITE
                    ? 'one@example.test'
                    : 'alternate@example.test'
            ),
        'Only MySQL handles the collision that differs from the supplied target',
    );

    $otherIndex['email'] = 'composite@example.test';
    $byComposite = await Models\Users::query($db)->upsert(
        vec[$otherIndex],
        vec[Models\UsersFields::name, Models\UsersFields::score],
        $emailUpdate,
    );
    $row = await Models\Users::query($db)->findOrFail(1);
    invariant(
        $byComposite > 0 && $row->email === 'composite@example.test',
        'A composite target updates the selected incoming field',
    );

    try {
        await Models\Users::query($db)->upsert(vec[$otherIndex], $email, vec[]);
        invariant_violation(
            'A plain insert fallback must report its duplicate',
        );
    } catch (\Exception $error) {
        invariant(
            $error is \PDOException || $error is \AsyncMysqlQueryException,
            'An empty update list retains the native duplicate constraint error',
        );
    }
    try {
        await Models\Users::query($db)->upsert(vec[$otherIndex], vec[]);
        invariant_violation('A nonempty batch must have a target');
    } catch (\InvalidArgumentException $error) {
        invariant(
            Str\contains($error->getMessage(), 'conflict-target'),
            'A nonempty batch requires at least one target column',
        );
    }

    try {
        await Models\Users::query($db)->upsert(
            vec[
                shape(
                    'id' => 50,
                    'name' => 'Fifty',
                    'email' => 'fifty@example.test',
                    'score' => 50,
                ),
                shape(
                    'id' => 51,
                    'name' => 'Fifty-one',
                    'email' => 'fifty-one@example.test',
                    'bio' => 'Different columns',
                ),
            ],
            $email,
        );
        invariant_violation(
            'Heterogeneous rows cannot bind to the same columns',
        );
    } catch (\HH\InvariantException $error) {
        $notInserted = await Models\Users::query($db)->find(50);
        invariant(
            Str\contains($error->getMessage(), 'Bulk insert') &&
                $notInserted is null,
            'A malformed batch is rejected before it can write any row',
        );
    }
}

async function upsert_optional_timestamps(
    Hacklar\Executor $db,
): Awaitable<void> {
    await $db->execute(Hacklar\Sql::raw(
        'CREATE TEMPORARY TABLE soft_delete_records (id BIGINT PRIMARY KEY, name VARCHAR(120) NOT NULL UNIQUE, archived_at DATETIME NULL, updated_at DATETIME NULL)',
    ));
    $old = '2012-01-01 00:00:00';
    await Models\SoftDeleteRecord::insertMany(
        vec[
            shape('id' => 1, 'name' => 'Keep first', 'updated_at' => $old),
            shape('id' => 2, 'name' => 'Keep second', 'updated_at' => $old),
        ],
        $db,
    );
    $model = new BatchClockRecord($db);
    $target = vec[Models\SoftDeleteRecordFields::id];
    $updated = await $model->newQuery()->upsert(
        vec[
            shape('id' => 1, 'name' => 'Ignored first'),
            shape('id' => 2, 'name' => 'Ignored second', 'updated_at' => $old),
            shape('id' => 3, 'name' => 'New with null', 'updated_at' => null),
        ],
        $target,
        vec[],
    );
    $records = await $model->newQuery()->orderBy(#id)->get();
    invariant(
        $updated > 0 &&
            $model->clockReads === 1 &&
            $records[0]->name === 'Keep first' &&
            $records[0]->updated_at === '2024-01-01 00:00:00' &&
            $records[1]->name === 'Keep second' &&
            $records[1]->updated_at === $old &&
            $records[2]->updated_at is null,
        'One model clock fills omitted timestamps and conflicts copy each incoming row timestamp',
    );

    await BatchClockRecord::withoutTimestamps(async () ==> {
        await $model->newQuery()->upsert(
            vec[
                shape('id' => 1, 'name' => 'Suppressed conflict'),
                shape('id' => 4, 'name' => 'Suppressed insert'),
            ],
            $target,
            vec[Models\SoftDeleteRecordFields::name],
        );
    });
    $kept = await $model->newQuery()->findOrFail(1);
    $new = await $model->newQuery()->findOrFail(4);
    invariant(
        $model->clockReads === 1 &&
            $kept->name === 'Suppressed conflict' &&
            $kept->updated_at === '2024-01-01 00:00:00' &&
            $new->updated_at is null,
        'Timestamp suppression preserves stored conflict values and nullable insert defaults',
    );
}
