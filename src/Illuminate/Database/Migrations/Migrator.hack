namespace Illuminate\Database\Migrations;

use namespace HH\Lib\C;
abstract final class Migrator {
    public static async function status(
        \Illuminate\Database\Connection $db,
        vec<\Lara\Migration> $migrations,
    ): Awaitable<dict<string, bool>> {
        $check = $db->dialect() === \Lara\Dialect::MYSQL
            ? \Lara\Sql::raw(
                'SELECT 1 FROM information_schema.tables WHERE table_schema=DATABASE() AND table_name = ',
            )
            : \Lara\Sql::raw('SELECT 1 FROM sqlite_master WHERE type = ')
                ->then(\Lara\Sql::value('table'))
                ->then(\Lara\Sql::raw(' AND name = '));
        $exists = await $db->execute(
            $check->then(\Lara\Sql::value('lara_migrations')),
        );
        $applied = keyset[];
        if (!C\is_empty($exists['rows'])) {
            $result = await $db->execute(
                \Lara\Sql::raw('SELECT id FROM lara_migrations'),
            );
            foreach ($result['rows'] as $row)
                $applied[] = ($row['id'] ?? null) as string;
        }
        $statuses = dict[];
        foreach ($migrations as $migration) {
            $id = $migration['id'];
            $statuses[$id] = C\contains($applied, $id);
        }
        return $statuses;
    }
    public static async function run(
        \Illuminate\Database\Connection $db,
        vec<\Lara\Migration> $migrations,
    ): Awaitable<vec<string>> {
        if ($db->dialect() === \Lara\Dialect::SQLITE) {
            return await $db->transaction(
                $tx ==> self::applyAll($tx, $migrations),
                1,
                true,
            );
        }
        return await $db->withConnection(async $conn ==> {
            $lock = \Lara\Sql::raw('CONCAT(')
                ->then(\Lara\Sql::value('lara:migrate:'))
                ->then(\Lara\Sql::raw(', SHA1(DATABASE()))'));
            $locked = await $conn->execute(
                \Lara\Sql::raw('SELECT GET_LOCK(')->then($lock)
                    ->then(\Lara\Sql::raw(', 30) AS acquired')),
            );
            invariant(
                \Lara\Value::integer($locked['rows'][0]['acquired'] ?? null) ===
                    1,
                'Migration lock timed out',
            );
            try {
                return await self::applyAll($conn, $migrations);
            } finally {
                await $conn->execute(
                    \Lara\Sql::raw('SELECT RELEASE_LOCK(')->then($lock)
                        ->then(\Lara\Sql::raw(')')),
                );
            }
        });
    }

    private static async function applyAll(
        \Lara\Executor $db,
        vec<\Lara\Migration> $migrations,
    ): Awaitable<vec<string>> {
        await $db->execute(
            \Lara\Sql::raw(
                'CREATE TABLE IF NOT EXISTS lara_migrations (id VARCHAR(190) PRIMARY KEY)',
            ),
        );
        $applied = vec[];
        foreach ($migrations as $migration) {
            if (await self::apply($db, $migration))
                $applied[] = $migration['id'];
        }
        return $applied;
    }

    private static async function apply(
        \Lara\Executor $db,
        \Lara\Migration $migration,
    ): Awaitable<bool> {
        $id = \Lara\Sql::value($migration['id']);
        $known = await $db->execute(
            \Lara\Sql::raw('SELECT id FROM lara_migrations WHERE id = ')->then(
                $id,
            ),
        );
        if (!C\is_empty($known['rows'])) return false;
        foreach ($migration['statements'] as $statement)
            await $db->execute($statement);
        await $db->execute(
            \Lara\Sql::raw('INSERT INTO lara_migrations (id) VALUES ')->then(
                $id->parens(),
            ),
        );
        return true;
    }
}
