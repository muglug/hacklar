namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyAggregateTest.php.
 *
 * The models are the generated DbtBma* fixtures. Laravel's
 * withSum('products as total_products', 'order_product.quantity') names a
 * pivot column by its table; here the relation label's pivotSum() takes
 * the pivot model's field and the alias, and withAggregate() adds it. The
 * pivot rows are created through the generated pivot models, as sync()
 * takes no per-id attributes.
 *
 * Left out:
 * - testWithSumExpression: the aggregate takes a column, not a raw
 *   expression.
 */
final class DatabaseEloquentBelongsToManyAggregateTest extends TestCase {
    public async function testWithSumDifferentTables(): Awaitable<void> {
        $db = await self::seed();
        $total = Models\DbtBmaOrder::relation(#products)
            ->pivotSum(
                Models\DbtBmaOrderProductFields::quantity,
                'total_products',
            );

        $order = await Models\DbtBmaOrder::query($db)
            ->withAggregate($total)
            ->firstOrFail();

        self::assertEquals(12, $order->getAggregate($total));
    }

    public async function testWithSumSameTable(): Awaitable<void> {
        $db = await self::seed();
        $total = Models\DbtBmaTransaction::relation(#allocatedTo)
            ->pivotSum(
                Models\DbtBmaAllocationFields::amount,
                'total_allocated',
            );

        $transaction = await Models\DbtBmaTransaction::query($db)
            ->withAggregate($total)
            ->firstOrFail();

        self::assertEquals(1200, $transaction->getAggregate($total));
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_bma_orders (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_bma_products (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_bma_order_product (order_id INTEGER NOT NULL, product_id INTEGER NOT NULL, quantity INTEGER NOT NULL, PRIMARY KEY (order_id, product_id))',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_bma_transactions (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, value INTEGER NOT NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_bma_allocations (from_id INTEGER NOT NULL, to_id INTEGER NOT NULL, amount INTEGER NOT NULL, PRIMARY KEY (from_id, to_id))',
        ));

        await Models\DbtBmaOrder::create(shape('id' => 1), $db);
        foreach (dict[1 => 3, 2 => 4, 3 => 5] as $id => $quantity) {
            await Models\DbtBmaProduct::create(shape('id' => $id), $db);
            await Models\DbtBmaOrderProduct::create(
                shape(
                    'order_id' => 1,
                    'product_id' => $id,
                    'quantity' => $quantity,
                ),
                $db,
            );
        }
        await Models\DbtBmaTransaction::create(
            shape('id' => 1, 'value' => 1200),
            $db,
        );
        foreach (dict[2 => 300, 3 => 400, 4 => 500] as $id => $amount) {
            await Models\DbtBmaTransaction::create(
                shape('id' => $id, 'value' => -$amount),
                $db,
            );
            await Models\DbtBmaAllocation::create(
                shape('from_id' => 1, 'to_id' => $id, 'amount' => $amount),
                $db,
            );
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_aggregate_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyAggregateTest())->run();
}
