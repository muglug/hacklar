namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\File;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\SqliteSchemaState;

/**
 * Port of laravel/framework tests/Database/DatabaseSqliteSchemaStateTest.php.
 *
 * The schema state dumps and loads in-process instead of through the
 * sqlite3 shell, so the tests run against real in-memory databases and a
 * temporary file rather than Process and Filesystem doubles. The dump
 * reads sqlite_master, so statements come out as SQLite stored them.
 * testDumpIncludesMigrationRows is added: migration rows are written as
 * INSERTs, with values quoted as the driver returns them.
 *
 * Left out:
 * - testLoadSchemaToDatabase: it checks the sqlite3 command line.
 * - testDumpRemovesShadowTablesPrintedWithoutIfNotExists: the dump never
 *   goes through the shell's output, so there is only one form.
 */
final class DatabaseSqliteSchemaStateTest extends TestCase {
    private static function path(): string {
        return \sys_get_temp_dir().
            '/hacklar-schema-'.
            \bin2hex(\random_bytes(6)).
            '.sql';
    }

    private static async function read(string $path): Awaitable<string> {
        $file = File\open_read_only($path);
        try {
            return await $file->readAllAsync();
        } finally {
            $file->close();
        }
    }

    public async function testLoadSchemaToInMemory(): Awaitable<void> {
        $path = self::path();
        $file = File\open_write_only($path, File\WriteMode::TRUNCATE);
        await $file->writeAllAsync(
            'CREATE TABLE IF NOT EXISTS "migrations" ("id" integer not null primary key autoincrement, "migration" varchar not null, "batch" integer not null);'.
            "\n",
        );
        $file->close();

        $connection = await SQLiteConnector::connect(':memory:');
        try {
            await (new SqliteSchemaState($connection))->load($path);
            self::assertTrue(
                await $connection->getSchemaBuilder()->hasTable('migrations'),
            );
        } finally {
            \unlink($path);
        }
    }

    public async function testDumpRemovesShadowTables(): Awaitable<void> {
        $connection = await SQLiteConnector::connect(':memory:');
        await $connection->statement(
            Sql::raw('create virtual table posts using fts5(body)'),
        );
        await $connection->statement(
            Sql::raw('create table "logs_data" ("id" integer primary key)'),
        );
        await $connection->statement(
            Sql::raw('create virtual table temp.logs using fts5(message)'),
        );

        $path = self::path();
        try {
            await (new SqliteSchemaState($connection))
                ->withMigrationTable(null)
                ->handleOutputUsing($_ ==> {})
                ->dump($connection, $path);

            self::assertSame(
                "CREATE VIRTUAL TABLE posts using fts5(body);\n".
                "CREATE TABLE \"logs_data\" (\"id\" integer primary key);\n",
                await self::read($path),
            );

            $copy = await SQLiteConnector::connect(':memory:');
            await (new SqliteSchemaState($copy))->load($path);
            $schema = $copy->getSchemaBuilder();
            self::assertTrue(await $schema->hasTable('posts'));
            self::assertTrue(await $schema->hasTable('logs_data'));
        } finally {
            \unlink($path);
        }
    }

    public async function testDumpIncludesMigrationRows(): Awaitable<void> {
        $connection = await SQLiteConnector::connect(':memory:');
        await $connection->statement(Sql::raw(
            'create table "lara_migrations" ("id" integer primary key autoincrement, "migration" varchar not null, "batch" integer not null)',
        ));
        await $connection->statement(Sql::raw(
            'insert into "lara_migrations" ("migration", "batch") values (\'2024_01_01_create_users\', 1)',
        ));

        $path = self::path();
        try {
            await (new SqliteSchemaState($connection))
                ->handleOutputUsing($_ ==> {})
                ->dump($connection, $path);
            self::assertStringContainsString(
                "INSERT INTO lara_migrations (id, migration, batch) VALUES ('1', '2024_01_01_create_users', '1');",
                await self::read($path),
            );
        } finally {
            \unlink($path);
        }
    }
}

<<__EntryPoint>>
async function database_sqlite_schema_state_test(): Awaitable<void> {
    await (new DatabaseSqliteSchemaStateTest())->run();
}
