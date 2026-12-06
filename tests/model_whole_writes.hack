namespace Hacklar\Test;

use namespace App\Models;
use namespace Hacklar;
use type Illuminate\Database\Connectors\SQLiteConnector;

final class WholeWriteUser extends Models\Users {
    const bool TIMESTAMPS = true;
    const ?string CREATED_AT = 'email';
    const ?string UPDATED_AT = 'bio';

    public Hacklar\Clock $clock;

    public function __construct(
        Hacklar\Executor $db,
        ?Models\UsersInsert $attributes = null,
    ) {
        parent::__construct($db, $attributes);
        $this->clock = new Hacklar\Clock('UTC', 1704067200);
    }

    <<__Override>>
    public function freshTimestamp(): \DateTimeImmutable {
        return $this->clock->now();
    }
}

<<__EntryPoint>>
async function model_whole_write_tests(): Awaitable<void> {
    $primary = await SQLiteConnector::connect(':memory:');
    $replica = await SQLiteConnector::connect(':memory:');
    try {
        foreach (vec[$primary, $replica] as $connection) {
            await $connection->execute(Hacklar\Sql::raw(
                'CREATE TABLE users (id BIGINT PRIMARY KEY, name TEXT NOT NULL, email TEXT NOT NULL, bio TEXT, score INTEGER NOT NULL)',
            ));
            await $connection->execute(Hacklar\Sql::raw(
                "INSERT INTO users VALUES (1, 'Snapshot', '2019-01-01 00:00:00', '2023-12-31 23:00:00', 10)",
            ));
        }
        await $primary->execute(
            Hacklar\Sql::raw('UPDATE users SET score = 99 WHERE id = 1'),
        );
        await $primary->execute(Hacklar\Sql::raw(
            "CREATE TRIGGER preserve_user_identity_and_creation BEFORE UPDATE OF id, email ON users BEGIN SELECT RAISE(ABORT, 'id and creation date must be excluded from UPDATE'); END",
        ));
        await $primary->execute(Hacklar\Sql::raw(
            "CREATE TRIGGER reload_user AFTER UPDATE OF name ON users WHEN substr(NEW.name, -5) <> ' [db]' BEGIN UPDATE users SET name = NEW.name || ' [db]', score = CASE WHEN NEW.name = 'Snapshot' THEN NEW.score + 1 ELSE NEW.score END WHERE id = OLD.id; END",
        ));

        $db = new Hacklar\ReadWriteConnection($primary, $replica, false);
        $user = (await WholeWriteUser::find($db, 1)) as WholeWriteUser;
        $alias = $user;
        $identity = \spl_object_hash($user);
        invariant(
            $user->isClean() &&
                $user->score === 10 &&
                $user->name === 'Snapshot',
            'An attached read populates public schema properties from its replica',
        );
        $saved = await $user->save();
        invariant(
            $saved &&
                \spl_object_hash($alias) === $identity &&
                $alias->name === 'Snapshot [db]' &&
                $alias->score === 11 &&
                $alias->bio === '2024-01-01 00:00:00' &&
                ($alias->getChanges()['name'] ?? null) === 'Snapshot [db]' &&
                Hacklar\Value::integer(
                    $alias->getChanges()['score'] ?? null,
                ) ===
                    11 &&
                ($alias->getPrevious()['name'] ?? null) === 'Snapshot' &&
                $alias->isClean(),
            'A clean save writes every eligible field and reloads trigger output on the same object from the primary: %s',
            \json_encode(shape(
                'row' => $alias->toRow(),
                'changes' => $alias->getChanges(),
                'previous' => $alias->getPrevious(),
                'dirty' => $alias->getDirty(),
            )) as string,
        );

        $alias->id = 2;
        $alias->email = '2029-01-01 00:00:00';
        $alias->name = 'Direct';
        $alias->bio = '2025-01-01 00:00:00';
        $user->clock->advance(60);
        invariant(
            $user->getAttribute(#name) === 'Direct' && $user->isDirty('name'),
            'Direct property writes are visible through typed attribute reads and dirty tracking',
        );
        $saved = await $user->save();
        $stored = await Models\Users::findRow($primary, 1);
        $relocated = await Models\Users::findRow($primary, 2);
        invariant(
            $saved &&
                $stored is nonnull &&
                $relocated is null &&
                $user->id === 1 &&
                $alias->email === '2019-01-01 00:00:00' &&
                $alias->bio === '2024-01-01 00:01:00' &&
                $alias->name === 'Direct [db]' &&
                $stored === $alias->toRow(),
            'A whole-model write preserves the identity and creation timestamp, refreshes the update timestamp, and syncs the stored row',
        );

        $alias->score = 90;
        $user->clock->advance(60);
        $partial = await $user->update(shape('name' => 'Partial'));
        $partialRow = await Models\Users::findRow($primary, 1);
        invariant(
            $partial &&
                $partialRow is nonnull &&
                $partialRow['name'] === 'Partial [db]' &&
                $alias->name === 'Partial [db]' &&
                ($alias->getChanges()['name'] ?? null) === 'Partial [db]' &&
                $partialRow['score'] === 11 &&
                $partialRow['bio'] === '2024-01-01 00:02:00' &&
                $alias->score === 90 &&
                $alias->isDirty('score') &&
                !\HH\Lib\C\contains_key($alias->getChanges(), 'score'),
            'A partial update writes only eligible supplied fields and the timestamp and leaves unrelated dirty fields pending',
        );

        $user->clock->advance(60);
        $saved = await $user->save();
        $final = await Models\Users::findRow($primary, 1);
        invariant(
            $saved &&
                $final is nonnull &&
                $final['score'] === 90 &&
                $alias->score === 90 &&
                $alias->isClean() &&
                $alias->bio === '2024-01-01 00:03:00',
            'The next whole-model save persists a previously excluded pending property',
        );
        echo "Whole-model writes and primary reloading passed\n";
    } finally {
        await $replica->close();
        await $primary->close();
    }
}
