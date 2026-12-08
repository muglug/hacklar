namespace Illuminate\Database\Schema;

use namespace HH\Lib\{Regex, Str};
use type Illuminate\Database\Connection;

/**
 * Laravel's MySQL schema state. The schema comes from SHOW CREATE TABLE
 * and SHOW CREATE VIEW through the connection rather than mysqldump, with
 * the AUTO_INCREMENT counters removed as Laravel removes them. Foreign key
 * checks are off while the dump loads, so tables load in any order.
 * Routines are not dumped. load() is not supported; see below.
 */
<<__Sealed(MariaDbSchemaState::class)>>
class MySqlSchemaState extends SchemaState {
    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function dump(
        Connection $connection,
        string $path,
    ): Awaitable<void> {
        $tables = await $connection->select(\Hacklar\Sql::raw(
            'select table_name as name, table_type as kind from information_schema.tables where table_schema = database() order by table_type, table_name',
        ));
        $statements = vec['SET FOREIGN_KEY_CHECKS=0'];
        foreach ($tables as $table) {
            $name = (string)($table['name'] ?? '');
            $view = ($table['kind'] ?? null) === 'VIEW';
            $row = await $connection->selectOne(
                (
                    $view
                        ? \Hacklar\Sql::raw('show create view ')
                        : \Hacklar\Sql::raw('show create table ')
                )
                    ->then(\Hacklar\Sql::identifier($name)),
            );
            $definition = (string)(
                $row is null
                    ? ''
                    : (
                        $view
                            ? ($row['Create View'] ?? '')
                            : ($row['Create Table'] ?? '')
                    )
            );
            $statements[] = Regex\replace(
                $definition,
                re'/\s+AUTO_INCREMENT=[0-9]+/iu',
                '',
            );
        }
        foreach (await $this->migrationData() as $insert)
            $statements[] = $insert;
        $statements[] = 'SET FOREIGN_KEY_CHECKS=1';
        await self::writeStatements($path, $statements);
        $this->emit(
            Str\format('Dumped %d statements', \HH\Lib\C\count($statements)),
        );
    }

    // Native MySQL queries are built only from literal formats, so the
    // dump's statements cannot run through the connection; Laravel also
    // loads it with the mysql client.
    /* HAKANA_IGNORE[UnusedInheritedMethod] Laravel API. */
    <<__Override>>
    public async function load(string $path): Awaitable<void> {
        throw new \RuntimeException(
            'Load the MySQL schema dump with the mysql client: mysql DATABASE < '.
            $path,
        );
    }
}
