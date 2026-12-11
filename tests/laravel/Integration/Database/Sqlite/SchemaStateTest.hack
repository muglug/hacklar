namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use namespace HH\Lib\{File, Str};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{Connection, SQLiteConnection};
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/Sqlite/SchemaStateTest.php.
 *
 * Each case runs on its own temp-file database (Laravel skips the cases
 * on :memory:), and the schema file goes to the temp directory instead of
 * database/schema. The schema state dumps in-process, so there is no
 * operating-system requirement.
 */
final class SchemaStateTest extends TestCase {
    private static async function withDatabase(
        (function(Connection, string): Awaitable<void>) $test,
    ): Awaitable<void> {
        $base = \sys_get_temp_dir().
            '/hacklar-schema-state-'.
            \bin2hex(\random_bytes(6));
        $database = $base.'.sqlite';
        $schema = $base.'-schema.sql';
        $config = dict['driver' => 'sqlite', 'database' => $database];
        $memory = await SQLiteConnector::open(':memory:');
        await $memory->getSchemaBuilder()->createDatabase($database);
        try {
            $connection = new SQLiteConnection(
                await (new SQLiteConnector())->connect($config),
                $database,
                '',
                $config,
            );
            await $test($connection, $schema);
        } finally {
            if (\file_exists($schema)) \unlink($schema);
            await $memory->getSchemaBuilder()->dropDatabaseIfExists($database);
        }
    }

    private static async function read(string $path): Awaitable<string> {
        $file = File\open_read_only($path);
        try {
            return await $file->readAllAsync();
        } finally {
            $file->close();
        }
    }

    public async function testSchemaDumpOnSqlite(): Awaitable<void> {
        await self::withDatabase(async ($connection, $path) ==> {
            await $connection->statement(Sql::raw(
                'CREATE TABLE IF NOT EXISTS migrations (id integer primary key autoincrement not null, migration varchar not null, batch integer not null);',
            ));
            await $connection->statement(Sql::raw(
                'CREATE TABLE users (id integer primary key autoincrement not null, email varchar not null, name varchar not null);',
            ));
            await $connection->statement(Sql::raw(
                "INSERT INTO users (email, name) VALUES ('taylor@laravel.com', 'Taylor Otwell');",
            ));
            self::assertNotNull(await $connection->selectOne(
                Sql::raw('select * from sqlite_sequence'),
            ));

            await $connection->getSchemaState()->dump($connection, $path);

            $dump = await self::read($path);
            self::assertStringContainsString('CREATE TABLE migrations', $dump);
            self::assertStringContainsString('CREATE TABLE users', $dump);
            self::assertFalse(Str\contains($dump, 'sqlite_sequence'));
        });
    }

    public async function testSchemaDumpWithoutMigrationDataOnSqlite(
    ): Awaitable<void> {
        await self::withDatabase(async ($connection, $path) ==> {
            await $connection->statement(Sql::raw(
                'CREATE TABLE IF NOT EXISTS migrations (id integer primary key autoincrement not null, migration varchar not null, batch integer not null);',
            ));
            await $connection->statement(Sql::raw(
                'CREATE TABLE users (id integer primary key autoincrement not null, email varchar not null, name varchar not null);',
            ));
            await $connection->statement(Sql::raw(
                "INSERT INTO migrations (migration, batch) VALUES ('2014_10_12_000000_create_users_table', 1);",
            ));

            await $connection->getSchemaState()
                ->withMigrationTable(null)
                ->dump($connection, $path);

            $dump = await self::read($path);
            self::assertStringContainsString('CREATE TABLE migrations', $dump);
            self::assertStringContainsString('CREATE TABLE users', $dump);
            self::assertFalse(Str\contains($dump, 'INSERT INTO "migrations"'));
        });
    }

    public async function testSchemaDumpWithFullTextSearchTableCanBeLoadedOnSqlite(
    ): Awaitable<void> {
        await self::withDatabase(async ($connection, $path) ==> {
            await $connection->statement(
                Sql::raw('CREATE VIRTUAL TABLE posts USING fts5(body);'),
            );

            await $connection->getSchemaState()->dump($connection, $path);
            await $connection->getSchemaBuilder()->dropAllTables();
            self::assertFalse(
                await $connection->getSchemaBuilder()->hasTable('posts'),
            );
            await $connection->getSchemaState()->load($path);

            self::assertTrue(
                await $connection->getSchemaBuilder()->hasTable('posts'),
            );
        });
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_schema_state_test(
): Awaitable<void> {
    await (new SchemaStateTest())->run();
}
