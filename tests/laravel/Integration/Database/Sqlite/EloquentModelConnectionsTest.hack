namespace Hacklar\Test\Laravel\Integration\Database\Sqlite;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Model;

/**
 * Port of laravel/framework tests/Integration/Database/Sqlite/EloquentModelConnectionsTest.php.
 *
 * The models are the generated DbtMcn* fixtures: DbtMcnParent with the
 * children and childrenDefaultConn2 relations, and DbtMcnConn2Child, whose
 * schema sets the "connection" option to conn2. Two in-memory SQLite
 * databases are registered as conn1 (the default) and conn2 on Model's
 * connection resolver. Model::on('conn2') is query() given that
 * connection; ChildModel::on('conn1') is query() given conn1.
 */
final class EloquentModelConnectionsTest extends TestCase {
    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        foreach (
            vec[
                Sql::raw(
                    'CREATE TABLE dbt_mcn_parents (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_mcn_children (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, parent_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_mcn_conn2_children (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, parent_id INTEGER NOT NULL)',
                ),
            ] as $ddl
        ) {
            await $db->execute($ddl);
        }
        return $db;
    }

    private static async function connections(
    ): Awaitable<(Connection, Connection)> {
        $conn1 = await self::database();
        $conn2 = await self::database();
        $manager = new \Illuminate\Database\DatabaseManager();
        $manager->add('conn1', $conn1, null);
        $manager->add('conn2', $conn2, null);
        $manager->setDefaultConnection('conn1');
        Model::setConnectionResolver($manager);
        return tuple($conn1, $conn2);
    }

    <<__Override>>
    protected function tearDown(): void {
        Model::unsetConnectionResolver();
    }

    public async function testChildObeysParentConnection(): Awaitable<void> {
        list($conn1, $conn2) = await self::connections();

        $parent1 = await Models\DbtMcnParent::create(
            shape('name' => 'parent1'),
            $conn1,
        );
        await $parent1->children()->create(shape('name' => 'childOnConn1'));
        $parents1 = await Models\DbtMcnParent::query()->with(#children)->get();
        self::assertSame(
            'childOnConn1',
            (await Models\DbtMcnChild::query($conn1)->firstOrFail())->name,
        );
        self::assertSame(
            'childOnConn1',
            (await $parent1->children()->firstOrFail())->name,
        );
        self::assertSame(
            'childOnConn1',
            $parents1[0]->getRelation(#children)[0]->name,
        );

        $parent2 = await Models\DbtMcnParent::query($conn2)
            ->create(shape('name' => 'parent2'));
        await $parent2->children()->create(shape('name' => 'childOnConn2'));
        $parents2 =
            await Models\DbtMcnParent::query($conn2)->with(#children)->get();
        self::assertSame(
            'childOnConn2',
            (await Models\DbtMcnChild::query($conn2)->firstOrFail())->name,
        );
        self::assertSame(
            'childOnConn2',
            (await $parent2->children()->firstOrFail())->name,
        );
        self::assertSame(
            'childOnConn2',
            $parents2[0]->getRelation(#children)[0]->name,
        );
    }

    public async function testChildUsesItsOwnConnectionIfSet(
    ): Awaitable<void> {
        list($conn1, $conn2) = await self::connections();

        $parent1 = await Models\DbtMcnParent::create(shape('name' => 'p'));
        await $parent1->childrenDefaultConn2()
            ->create(shape('name' => 'childAlwaysOnConn2'));
        $parents1 = await Models\DbtMcnParent::query()
            ->with(#childrenDefaultConn2)
            ->get();

        self::assertSame(
            'childAlwaysOnConn2',
            (await Models\DbtMcnConn2Child::query()->firstOrFail())->name,
        );
        self::assertSame(
            1,
            await Models\DbtMcnConn2Child::query($conn2)->count(),
        );
        self::assertSame(
            0,
            await Models\DbtMcnConn2Child::query($conn1)->count(),
        );
        self::assertSame(
            'childAlwaysOnConn2',
            (await $parent1->childrenDefaultConn2()->firstOrFail())->name,
        );
        self::assertSame(
            'childAlwaysOnConn2',
            $parents1[0]->getRelation(#childrenDefaultConn2)[0]->name,
        );
    }

    public async function testChildUsesItsOwnConnectionIfSetEvenIfParentExplicitConnection(
    ): Awaitable<void> {
        list($conn1, $conn2) = await self::connections();

        $parent1 = await Models\DbtMcnParent::query($conn1)
            ->create(shape('name' => 'p'));
        await $parent1->childrenDefaultConn2()
            ->create(shape('name' => 'childAlwaysOnConn2'));
        $parents1 = await Models\DbtMcnParent::query($conn1)
            ->with(#childrenDefaultConn2)
            ->get();

        self::assertSame(
            'childAlwaysOnConn2',
            (await Models\DbtMcnConn2Child::query()->firstOrFail())->name,
        );
        self::assertSame(
            1,
            await Models\DbtMcnConn2Child::query($conn2)->count(),
        );
        self::assertSame(
            'childAlwaysOnConn2',
            (await $parent1->childrenDefaultConn2()->firstOrFail())->name,
        );
        self::assertSame(
            'childAlwaysOnConn2',
            $parents1[0]->getRelation(#childrenDefaultConn2)[0]->name,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_eloquent_model_connections_test(
): Awaitable<void> {
    await (new EloquentModelConnectionsTest())->run();
}
