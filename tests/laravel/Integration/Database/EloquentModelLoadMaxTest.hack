namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelLoadMaxTest.php.
 *
 * Hack-forced differences:
 * - Relations and columns are the generated labels (see
 *   load_aggregate_database()) and the values are read with
 *   getAggregate(), where Laravel reads the dynamic
 *   related1_max_number attribute.
 * - loadMax() takes one relation; several relations are projected with
 *   loadAggregate() in one query.
 */
final class EloquentModelLoadMaxTest extends TestCase {
    public async function testLoadMaxSingleRelation(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();
        $db->enableQueryLog();

        await $model->loadMax(
            Models\RelUserRelations::posts,
            Models\RelPostFields::id,
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertEquals(
            11,
            $model->getAggregate(
                Models\RelUserRelations::posts->max(Models\RelPostFields::id),
            ),
        );
    }

    public async function testLoadMaxMultipleRelations(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();
        $db->enableQueryLog();

        await $model->loadAggregate(
            Models\RelUserRelations::posts->max(Models\RelPostFields::id),
            Models\RelUserRelations::contract->max(
                Models\RelContractFields::id,
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertEquals(
            11,
            $model->getAggregate(
                Models\RelUserRelations::posts->max(Models\RelPostFields::id),
            ),
        );
        self::assertEquals(
            12,
            $model->getAggregate(
                Models\RelUserRelations::contract->max(
                    Models\RelContractFields::id,
                ),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_load_max_test(
): Awaitable<void> {
    await (new EloquentModelLoadMaxTest())->run();
}
