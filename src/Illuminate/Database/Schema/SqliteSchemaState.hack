namespace Illuminate\Database\Schema;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Database\Connection;

/**
 * Laravel's SQLite schema state. The schema comes from sqlite_master
 * rather than the sqlite3 shell's ".schema", without SQLite's internal
 * tables or the shadow tables of virtual tables.
 */
final class SqliteSchemaState extends SchemaState {
    <<__Override>>
    public async function dump(
        Connection $connection,
        string $path,
    ): Awaitable<void> {
        $shadow = Vec\map(
            Vec\filter(
                await $connection->select(\Hacklar\Sql::raw(
                    'select name, type from pragma_table_list where schema = \'main\'',
                )),
                $row ==> ($row['type'] ?? null) === 'shadow',
            ),
            $row ==> (string)($row['name'] ?? ''),
        );
        $rows = await $connection->select(\Hacklar\Sql::raw(
            "select name, sql from sqlite_master where sql is not null and name not like 'sqlite\\_%%' escape '\\' order by case type when 'table' then 0 when 'index' then 1 when 'view' then 2 else 3 end, rowid",
        ));
        $statements = vec[];
        foreach ($rows as $row) {
            $name = (string)($row['name'] ?? '');
            if (\HH\Lib\C\contains($shadow, $name)) continue;
            $statements[] = (string)($row['sql'] ?? '');
        }
        foreach (await $this->migrationData() as $insert)
            $statements[] = $insert;
        await self::writeStatements($path, $statements);
        $this->emit(
            Str\format('Dumped %d statements', \HH\Lib\C\count($statements)),
        );
    }

    <<__Override>>
    public function load(string $path): Awaitable<void> {
        return $this->loadStatements($path);
    }
}
