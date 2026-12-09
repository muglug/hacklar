namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelLoadCountTest.php.
 *
 * Hack-forced differences:
 * - Relations are the generated labels (see load_aggregate_database())
 *   and the counts are read with getAggregate(), where Laravel reads the
 *   dynamic related1_count attribute.
 *
 * Left out:
 * - testLoadCountDeletedRelations: the relation fixtures have no
 *   soft-deleting related model.
 */
final class EloquentModelLoadCountTest extends TestCase {
    public async function testLoadCountSingleRelation(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();
        $db->enableQueryLog();

        await $model->loadCount(#posts);

        self::assertCount(1, $db->getQueryLog());
        self::assertSame(
            2,
            $model->getAggregate(Models\RelUser::relation(#posts)->count()),
        );
    }

    public async function testLoadCountMultipleRelations(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();
        $db->enableQueryLog();

        await $model->loadCount(#posts, #contract);

        self::assertCount(1, $db->getQueryLog());
        self::assertSame(
            2,
            $model->getAggregate(Models\RelUser::relation(#posts)->count()),
        );
        self::assertSame(
            1,
            $model->getAggregate(Models\RelUser::relation(#contract)->count()),
        );
    }

    public async function testLoadExists(): Awaitable<void> {
        $db = await load_aggregate_database();
        $model = await Models\RelUser::query($db)->firstOrFail();

        await $model->loadExists(#posts);

        self::assertTrue(
            $model->getAggregate(Models\RelUser::relation(#posts)->exists()),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_load_count_test(
): Awaitable<void> {
    await (new EloquentModelLoadCountTest())->run();
}
