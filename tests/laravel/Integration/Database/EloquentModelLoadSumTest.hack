namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelLoadSumTest.php.
 *
 * Hack-forced differences:
 * - Relations and columns are the generated labels (see
 *   load_aggregate_database()) and the values are read with
 *   getAggregate(), where Laravel reads the dynamic
 *   related1_sum_number attribute.
 * - loadSum() takes one relation; several relations are projected with
 *   loadAggregate() in one query.
 */
final class EloquentModelLoadSumTest extends TestCase {
    public async function testLoadSumSingleRelation(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();
        $db->enableQueryLog();

        await $model->loadSum(
            Models\RelUserRelations::posts,
            Models\RelPostFields::id,
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertEquals(
            21,
            $model->getAggregate(
                Models\RelUserRelations::posts->sum(Models\RelPostFields::id),
            ),
        );
    }

    public async function testLoadSumMultipleRelations(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();
        $db->enableQueryLog();

        await $model->loadAggregate(
            Models\RelUserRelations::posts->sum(Models\RelPostFields::id),
            Models\RelUserRelations::contract->sum(
                Models\RelContractFields::id,
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertEquals(
            21,
            $model->getAggregate(
                Models\RelUserRelations::posts->sum(Models\RelPostFields::id),
            ),
        );
        self::assertEquals(
            12,
            $model->getAggregate(
                Models\RelUserRelations::contract->sum(
                    Models\RelContractFields::id,
                ),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_load_sum_test(
): Awaitable<void> {
    await (new EloquentModelLoadSumTest())->run();
}
