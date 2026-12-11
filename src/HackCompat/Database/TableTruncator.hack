namespace HackCompat\Database;

use namespace HH\Lib\{C, Vec};
use type Hacklar\{Dialect, Executor, Sql};

/**
 * Runs a query grammar's compileTruncate statements: Laravel's
 * Builder::truncate() loop, shared with callers that truncate a table by
 * name (DatabaseTruncation), since the typed query builder needs a model
 * class. On SQLite the sqlite_sequence reset runs only when SQLite has
 * created that table; Laravel's statement fails on a database with no
 * AUTOINCREMENT table.
 */
final abstract class TableTruncator {
    public static async function truncate(
        Executor $db,
        \Illuminate\Database\Query\Grammars\Grammar $grammar,
        string $table,
    ): Awaitable<void> {
        $statements = $grammar->compileTruncate($table);
        if ($db->dialect() === Dialect::SQLITE) {
            $sequence = await $db->execute(Sql::raw(
                "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = 'sqlite_sequence'",
            ));
            if (C\is_empty($sequence['rows']))
                $statements = Vec\drop($statements, 1);
        }
        foreach ($statements as $statement)
            await $db->execute($statement);
    }
}
