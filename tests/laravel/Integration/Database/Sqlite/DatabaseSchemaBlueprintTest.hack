namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use namespace HH\Lib\Vec;
use type Hacklar\Dialect;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Schema\{Blueprint, Builder};
use type Illuminate\Database\Schema\Grammars\Grammar;

/**
 * Port of laravel/framework
 * tests/Integration/Database/Sqlite/DatabaseSchemaBlueprintTest.php.
 *
 * Tables live in an in-memory SQLite database. getBlueprint() swaps the
 * connection's schema grammar; here the blueprint takes the grammar
 * itself (Grammar::for($dialect)), so the MySQL expectations are checked
 * from the same blueprints.
 *
 * Left out:
 * - The SQLite statements of testRenamingAndChangingColumnsWork,
 *   testChangingColumnWithCollationWorks, testChangingCharColumnsWork,
 *   testChangingPrimaryAutoincrementColumnsToNonAutoincrementColumnsWork,
 *   testChangingDoubleColumnsWork, testChangingColumnsWithDefaultWorks,
 *   testAddUniqueIndexWithoutNameWorks, testAddUniqueIndexWithNameWorks,
 *   testDropIndexOnColumnChangeWorks and testRenameIndexWorks: SQLite's
 *   table rebuild (Laravel's BlueprintState), which reads the live table,
 *   is not ported; those blueprints throw on SQLite.
 * - testNativeColumnModifyingOnPostgreSql, testNativeColumnModifyingOnSqlServer
 *   and the PostgreSQL and SQL Server statements of the other cases: those
 *   drivers are not ported.
 */
final class DatabaseSchemaBlueprintTest extends TestCase {
    private static async function schema(): Awaitable<Builder> {
        return (await SQLiteConnector::open(':memory:'))->getSchemaBuilder();
    }

    private static function mysqlSql(
        string $table,
        (function(Blueprint): void) $callback,
    ): vec<string> {
        return Vec\map(
            (new Blueprint(Grammar::for(Dialect::MYSQL), $table, $callback))
                ->toSql(),
            $sql ==> $sql->text(),
        );
    }

    public async function testRenamingColumnsWorks(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('test', (Blueprint $table) ==> {
            $table->string('foo');
            $table->string('baz');
        });
        await $schema->table('test', (Blueprint $table) ==> {
            $table->renameColumn('foo', 'bar');
            $table->renameColumn('baz', 'qux');
        });
        self::assertFalse(await $schema->hasColumn('test', 'foo'));
        self::assertFalse(await $schema->hasColumn('test', 'baz'));
        self::assertTrue(await $schema->hasColumns('test', vec['bar', 'qux']));
    }

    public function testRenameIndexWorks(): void {
        self::assertSame(
            vec['alter table `users` rename index `index1` to `index2`'],
            self::mysqlSql('users', $table ==> {
                $table->renameIndex('index1', 'index2');
            }),
        );
    }

    public function testAddUniqueIndexWithoutNameWorks(): void {
        self::assertSame(
            vec[
                'alter table `users` modify `name` varchar(255) null',
                'alter table `users` add unique `users_name_unique`(`name`)',
            ],
            self::mysqlSql('users', $table ==> {
                $table->string('name')->nullable()->unique()->change();
            }),
        );
    }

    public function testAddUniqueIndexWithNameWorks(): void {
        self::assertSame(
            vec[
                'alter table `users` modify `name` int unsigned null',
                'alter table `users` add unique `index1`(`name`)',
            ],
            self::mysqlSql('users', $table ==> {
                $table->unsignedInteger('name')
                    ->nullable()
                    ->unique('index1')
                    ->change();
            }),
        );
    }

    public async function testAddColumnNamedCreateWorks(): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('users', (Blueprint $table) ==> {
            $table->string('name');
        });
        await $schema->table('users', (Blueprint $table) ==> {
            $table->string('create')->nullable();
        });
        self::assertTrue(await $schema->hasColumn('users', 'create'));
    }

    public function testDropIndexOnColumnChangeWorks(): void {
        self::assertContains(
            'alter table `users` drop index `users_name_unique`',
            self::mysqlSql('users', $table ==> {
                $table->string('name')->nullable()->unique(false)->change();
            }),
        );
    }

    public async function testItDoesNotSetPrecisionHigherThanSupportedWhenRenamingTimestamps(
    ): Awaitable<void> {
        $schema = await self::schema();
        await $schema->create('users', (Blueprint $table) ==> {
            $table->timestamp('created_at');
        });
        await $schema->table('users', (Blueprint $table) ==> {
            $table->renameColumn('created_at', 'new_created_at');
        });
        self::assertTrue(await $schema->hasColumn('users', 'new_created_at'));
    }

    public async function testItEnsuresDroppingForeignKeyIsAvailable(
    ): Awaitable<void> {
        $schema = await self::schema();
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $schema->table('users', (Blueprint $table) ==> {
                $table->dropForeign('something');
            }),
            'This database driver does not support dropping foreign keys by name.',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_database_schema_blueprint_test(
): Awaitable<void> {
    await (new DatabaseSchemaBlueprintTest())->run();
}
