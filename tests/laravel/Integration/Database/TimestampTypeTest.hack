namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Schema\{Blueprint, Builder};

/**
 * Port of laravel/framework tests/Integration/Database/TimestampTypeTest.php.
 *
 * Each test builds the table through the schema builder of MySQL; the file
 * runs in the MySQL suite.
 *
 * Left out:
 * - The SQLite runs: change() on SQLite needs Laravel's table rebuild,
 *   which the schema builder does not port, so the tests return early
 *   there.
 * - testChangeStringColumnToTimestampColumn: MySQL and MariaDB only, and
 *   it compiles a Blueprint built from a callback without running it.
 */
final class TimestampTypeTest extends TestCase {
    public async function testChangeDatetimeColumnToTimestampColumn(
    ): Awaitable<void> {
        if (!self::mysql()) return;
        $schema = await self::schema();
        await $schema->create('dbt_timestamp_test', (Blueprint $table) ==> {
            $table->addColumn('datetime', 'datetime_to_timestamp');
        });

        await $schema->table('dbt_timestamp_test', (Blueprint $table) ==> {
            $table->timestamp('datetime_to_timestamp')->nullable()->change();
        });

        self::assertTrue(
            await $schema->hasColumn(
                'dbt_timestamp_test',
                'datetime_to_timestamp',
            ),
        );
        // Only MySQL, MariaDB, and PostgreSQL actually have a timestamp type.
        self::assertSame(
            'timestamp',
            await $schema->getColumnType(
                'dbt_timestamp_test',
                'datetime_to_timestamp',
            ),
        );
    }

    public async function testChangeTimestampColumnToDatetimeColumn(
    ): Awaitable<void> {
        if (!self::mysql()) return;
        $schema = await self::schema();
        await $schema->create('dbt_timestamp_test', (Blueprint $table) ==> {
            $table->addColumn('timestamp', 'timestamp_to_datetime');
        });

        await $schema->table('dbt_timestamp_test', (Blueprint $table) ==> {
            $table->dateTime('timestamp_to_datetime')->nullable()->change();
        });

        self::assertTrue(
            await $schema->hasColumn(
                'dbt_timestamp_test',
                'timestamp_to_datetime',
            ),
        );
        self::assertSame(
            'datetime',
            await $schema->getColumnType(
                'dbt_timestamp_test',
                'timestamp_to_datetime',
            ),
        );
    }

    private static function mysql(): bool {
        return \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    }

    private static async function schema(): Awaitable<Builder> {
        $db = await (
            self::mysql()
                ? \App\connect()
                : \Illuminate\Database\Connectors\SQLiteConnector::open(
                    ':memory:',
                )
        );
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_timestamp_test');
        return $schema;
    }
}

<<__EntryPoint>>
async function laravel_integration_timestamp_type_test(): Awaitable<void> {
    await (new TimestampTypeTest())->run();
}
