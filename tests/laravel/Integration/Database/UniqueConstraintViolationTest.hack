namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Blueprint;
use type Illuminate\Database\UniqueConstraintViolationException;

/**
 * Port of laravel/framework tests/Integration/Database/UniqueConstraintViolationTest.php.
 *
 * The two tables become the fixtures DbtUniqueSingle and
 * DbtUniqueComposite, created through the schema builder on an in-memory
 * SQLite database, or on MySQL when DB_CONNECTION is mysql (the file runs
 * in both suites). A case for the other driver passes without asserting,
 * as #[RequiresDatabase] skips it.
 *
 * Left out:
 * - The PostgreSQL and SQL Server cases: those drivers are not ported.
 */
final class UniqueConstraintViolationTest extends TestCase {
    public async function testSqliteUniqueConstraint(): Awaitable<void> {
        if (self::mysql()) return;
        $e = await self::createUniqueModel();
        self::assertSame(vec['name'], $e->columns);
        self::assertNull($e->index);
    }

    public async function testSqliteUniqueCompositeConstraint(
    ): Awaitable<void> {
        if (self::mysql()) return;
        $e = await self::createCompositeModel();
        self::assertSame(vec['first_name', 'last_name'], $e->columns);
        self::assertNull($e->index);
    }

    public async function testMysqlUniqueConstraint(): Awaitable<void> {
        if (!self::mysql()) return;
        $e = await self::createUniqueModel();
        self::assertSame('single_unique_idx', $e->index);
        self::assertSame(vec[], $e->columns);
    }

    public async function testMysqlUniqueCompositeConstraint(
    ): Awaitable<void> {
        if (!self::mysql()) return;
        $e = await self::createCompositeModel();
        self::assertSame('unique_composite_idx', $e->index);
        self::assertSame(vec[], $e->columns);
    }

    private static async function createUniqueModel(
    ): Awaitable<UniqueConstraintViolationException> {
        $db = await self::database();
        await Models\DbtUniqueSingle::query($db)->create(
            shape('name' => 'test'),
        );
        try {
            await Models\DbtUniqueSingle::query($db)
                ->create(shape('name' => 'test'));
        } catch (UniqueConstraintViolationException $e) {
            return $e;
        }
        self::fail('No exception was thrown');
    }

    private static async function createCompositeModel(
    ): Awaitable<UniqueConstraintViolationException> {
        $db = await self::database();
        await Models\DbtUniqueComposite::query($db)->create(
            shape('first_name' => 'Taylor', 'last_name' => 'Otwell'),
        );
        try {
            await Models\DbtUniqueComposite::query($db)->create(
                shape('first_name' => 'Taylor', 'last_name' => 'Otwell'),
            );
        } catch (UniqueConstraintViolationException $e) {
            return $e;
        }
        self::fail('No exception was thrown');
    }

    private static function mysql(): bool {
        return \App\setting('DB_CONNECTION', 'sqlite') === 'mysql';
    }

    private static async function database(): Awaitable<Connection> {
        $db = await (
            self::mysql()
                ? \App\connect()
                : \Illuminate\Database\Connectors\SQLiteConnector::open(
                    ':memory:',
                )
        );
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_unique_single');
        await $schema->dropIfExists('dbt_unique_composite');
        await $schema->create('dbt_unique_single', (Blueprint $table) ==> {
            $table->id();
            $table->string('name')->unique('single_unique_idx');
        });
        await $schema->create(
            'dbt_unique_composite',
            (Blueprint $table) ==> {
                $table->id();
                $table->string('first_name');
                $table->string('last_name');
                $table->unique(
                    vec['first_name', 'last_name'],
                    'unique_composite_idx',
                );
            },
        );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_unique_constraint_violation_test(
): Awaitable<void> {
    await (new UniqueConstraintViolationTest())->run();
}
