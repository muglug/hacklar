namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelLoadMinTest.php.
 *
 * Hack-forced differences:
 * - Relations and columns are the generated labels (see
 *   load_aggregate_database()) and the values are read with
 *   getAggregate(), where Laravel reads the dynamic
 *   related1_min_number attribute.
 * - loadMin() takes one relation; several relations are projected with
 *   loadAggregate() in one query.
 */
final class EloquentModelLoadMinTest extends TestCase {
    public async function testLoadMinSingleRelation(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();
        $db->enableQueryLog();

        await $model->loadMin(
            Models\RelUserRelations::posts,
            Models\RelPostFields::id,
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertEquals(
            10,
            $model->getAggregate(
                Models\RelUserRelations::posts->min(Models\RelPostFields::id),
            ),
        );
    }

    public async function testLoadMinMultipleRelations(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();
        $db->enableQueryLog();

        await $model->loadAggregate(
            Models\RelUserRelations::posts->min(Models\RelPostFields::id),
            Models\RelUserRelations::contract->min(
                Models\RelContractFields::id,
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertEquals(
            10,
            $model->getAggregate(
                Models\RelUserRelations::posts->min(Models\RelPostFields::id),
            ),
        );
        self::assertEquals(
            12,
            $model->getAggregate(
                Models\RelUserRelations::contract->min(
                    Models\RelContractFields::id,
                ),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_load_min_test(
): Awaitable<void> {
    await (new EloquentModelLoadMinTest())->run();
}
