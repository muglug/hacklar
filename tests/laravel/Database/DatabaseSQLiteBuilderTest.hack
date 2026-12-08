namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\SQLiteBuilder;

/**
 * Port of laravel/framework tests/Database/DatabaseSQLiteBuilderTest.php.
 *
 * The File facade expectations become real files in the system temp
 * directory: a path in a missing directory stands in for File::put()
 * returning false, and a directory for File::delete() failing.
 */
final class DatabaseSQLiteBuilderTest extends TestCase {
    public async function testCreateDatabase(): Awaitable<void> {
        $builder = await self::builder();
        $path = \sys_get_temp_dir().'/dbt_temporary_database_a_'.\getmypid();

        self::assertTrue(await $builder->createDatabase($path));
        self::assertFileExists($path);
        \unlink($path);

        self::assertFalse(
            await $builder->createDatabase(
                \sys_get_temp_dir().'/dbt_missing_dir_'.\getmypid().'/db',
            ),
        );
    }

    public async function testDropDatabaseIfExists(): Awaitable<void> {
        $builder = await self::builder();
        $path = \sys_get_temp_dir().'/dbt_temporary_database_b_'.\getmypid();
        \file_put_contents($path, '');

        self::assertTrue(await $builder->dropDatabaseIfExists($path));
        self::assertFileDoesNotExist($path);

        self::assertTrue(await $builder->dropDatabaseIfExists($path));

        $directory =
            \sys_get_temp_dir().'/dbt_temporary_database_c_'.\getmypid();
        \mkdir($directory);
        try {
            self::assertFalse(await $builder->dropDatabaseIfExists($directory));
        } finally {
            \rmdir($directory);
        }
    }

    private static async function builder(): Awaitable<SQLiteBuilder> {
        $connection = await SQLiteConnector::open(':memory:');
        $builder = $connection->getSchemaBuilder();
        invariant(
            $builder is SQLiteBuilder,
            'SQLite connections build SQLite schemas',
        );
        return $builder;
    }
}

<<__EntryPoint>>
async function laravel_database_sqlite_builder_test(): Awaitable<void> {
    await (new DatabaseSQLiteBuilderTest())->run();
}
