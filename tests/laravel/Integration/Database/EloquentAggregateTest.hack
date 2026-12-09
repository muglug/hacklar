namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Comparison;
use type HackCompat\Database\Aggregate;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentAggregateTest.php.
 *
 * The users table becomes the fixture DbtAggregateUser over an in-memory
 * SQLite database. numericAggregate() takes the Aggregate enum and column
 * labels in place of the function name and a column array.
 */
final class EloquentAggregateTest extends TestCase {
    public async function testMinMax(): Awaitable<void> {
        $db = await self::seed(vec[-1, -1, 0, 1, 2, null]);
        $q = () ==> Models\DbtAggregateUser::query($db);

        self::assertEquals(-1, await $q()->min(#balance));
        self::assertNull(await $q()->where(#name, 'no-name')->min(#balance));
        self::assertEquals(
            1,
            await $q()->where(#c, 3, Comparison::GT)->min(#balance),
        );

        self::assertEquals(2, await $q()->max(#balance));
        self::assertNull(await $q()->where(#name, 'no-name')->max(#balance));
        self::assertEquals(
            0,
            await $q()->where(#c, 4, Comparison::LT)->max(#balance),
        );
    }

    public async function testAvg(): Awaitable<void> {
        $db = await self::seed(vec[-10, -10, 0, 10, 20, null]);
        $q = () ==> Models\DbtAggregateUser::query($db);

        self::assertEquals(2, await $q()->avg(#balance));
        self::assertNull(await $q()->where(#name, 'no-name')->avg(#balance));
        self::assertEquals(
            15,
            await $q()->where(#c, 3, Comparison::GT)->avg(#balance),
        );

        self::assertEquals(2, await $q()->average(#balance));
        self::assertNull(
            await $q()->where(#name, 'no-name')->average(#balance),
        );
        self::assertEquals(
            -10,
            await $q()->where(#c, 3, Comparison::LT)->average(#balance),
        );
    }

    public async function testSum(): Awaitable<void> {
        $db = await self::seed(vec[-11, -10, 0, 12, null]);
        $q = () ==> Models\DbtAggregateUser::query($db);

        self::assertEquals(-9, await $q()->sum(#balance));
        $result = await $q()->where(#name, 'no-name')->sum(#balance);
        self::assertNotNull($result);
        self::assertEquals(0, $result);
        self::assertEquals(
            2,
            await $q()->where(#c, 1, Comparison::GT)->sum(#balance),
        );
    }

    public async function testNumericAggregate(): Awaitable<void> {
        $db = await self::seed(vec[40, -40, 0, 20, null]);
        $q = () ==> Models\DbtAggregateUser::query($db);

        self::assertEquals(
            20,
            await $q()->numericAggregate(Aggregate::Sum, #balance),
        );
        // When calculating the average, rows with NULL values are excluded.
        self::assertEquals(
            5,
            await $q()->numericAggregate(Aggregate::Avg, #balance),
        );
        self::assertEquals(
            40,
            await $q()->numericAggregate(Aggregate::Max, #balance),
        );
        self::assertEquals(
            -40,
            await $q()->numericAggregate(Aggregate::Min, #balance),
        );
    }

    private static async function seed(
        vec<?int> $balances,
    ): Awaitable<Connection> {
        $db = await integration_database();
        foreach ($balances as $i => $balance) {
            await Models\DbtAggregateUser::create(
                shape(
                    'c' => $i + 1,
                    'name' => 'test-name'.($i + 1),
                    'balance' => $balance,
                ),
                $db,
            );
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_aggregate_test(): Awaitable<void> {
    await (new EloquentAggregateTest())->run();
}
