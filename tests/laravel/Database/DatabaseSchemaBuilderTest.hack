namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\{Blueprint, Builder};

/**
 * Port of laravel/framework tests/Database/DatabaseSchemaBuilderTest.php.
 *
 * The connection, grammar and processor doubles become an in-memory
 * SQLite connection: createDatabase and dropDatabaseIfExists run under
 * pretend() and the test checks the compiled statements; the column and
 * table checks run against a real prefixed table. The schema grammar
 * wraps values in backticks on every dialect.
 *
 * Left out: none of the upstream cases; the doubles' call expectations
 * are covered by the results instead.
 */
final class DatabaseSchemaBuilderTest extends TestCase {
    public async function testCreateDatabase(): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $builder = new Builder($db);
        $queries = await $db->pretend(async $_ ==> {
            self::assertTrue(await $builder->createDatabase('foo'));
        });
        self::assertSame(
            vec['create database `foo`'],
            Vec\map($queries, $q ==> $q['query']),
        );
    }

    public async function testDropDatabaseIfExists(): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        $builder = new Builder($db);
        $queries = await $db->pretend(async $_ ==> {
            self::assertTrue(await $builder->dropDatabaseIfExists('foo'));
        });
        self::assertSame(
            vec['drop database if exists `foo`'],
            Vec\map($queries, $q ==> $q['query']),
        );
    }

    public async function testHasTableCorrectlyCallsGrammar(): Awaitable<void> {
        $builder = await self::prefixedBuilder();
        self::assertTrue(await $builder->hasTable('users'));
        self::assertFalse(await $builder->hasTable('prefix_users'));
    }

    public async function testTableHasColumns(): Awaitable<void> {
        $builder = await self::prefixedBuilder();
        self::assertTrue(
            await $builder->hasColumns('users', vec['id', 'firstname']),
        );
        self::assertFalse(
            await $builder->hasColumns('users', vec['id', 'address']),
        );
    }

    public async function testGetColumnTypeAddsPrefix(): Awaitable<void> {
        $builder = await self::prefixedBuilder();
        self::assertSame(
            'integer',
            await $builder->getColumnType('users', 'id'),
        );
    }

    private static async function prefixedBuilder(): Awaitable<Builder> {
        $db = await SQLiteConnector::open(':memory:');
        $db->setTablePrefix('prefix_');
        $builder = $db->getSchemaBuilder();
        await $builder->create('users', (Blueprint $table) ==> {
            $table->integer('id');
            $table->string('firstname');
        });
        return $builder;
    }
}

<<__EntryPoint>>
async function laravel_database_schema_builder_test(): Awaitable<void> {
    await (new DatabaseSchemaBuilderTest())->run();
}
