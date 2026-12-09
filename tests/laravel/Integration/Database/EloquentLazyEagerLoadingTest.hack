namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentLazyEagerLoadingTest.php.
 *
 * The one, two and three tables become the fixtures DbtLazyOne, DbtLazyTwo
 * and DbtLazyThree over an in-memory SQLite database.
 *
 * Hack-forced differences:
 * - Model1's protected $with = ['twos'] becomes a newQuery() override that
 *   eager loads twos, as Laravel's newQuery() applies $with; the model is
 *   created through the generated base class and found through the
 *   subclass.
 */
final class EloquentLazyEagerLoadingTest extends TestCase {
    public async function testItBasic(): Awaitable<void> {
        $db = await integration_database();
        $one = await Models\DbtLazyOne::create(shape(), $db);
        await $one->twos()->create(shape());
        await $one->threes()->create(shape());

        $model = await DbtLazyOneWithTwos::query($db)->findOrFail($one->id);

        self::assertTrue(
            $model->relationLoaded(Models\DbtLazyOneRelations::twos),
        );
        self::assertFalse(
            $model->relationLoaded(Models\DbtLazyOneRelations::threes),
        );

        $db->enableQueryLog();

        await $model->load(Models\DbtLazyOneRelations::threes);

        self::assertCount(1, $db->getQueryLog());
        self::assertTrue(
            $model->relationLoaded(Models\DbtLazyOneRelations::threes),
        );
    }
}

final class DbtLazyOneWithTwos extends Models\DbtLazyOne {
    <<__Override>>
    public function newQuery(): Models\DbtLazyOneQuery {
        return parent::newQuery()->with(Models\DbtLazyOneRelations::twos);
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_lazy_eager_loading_test(
): Awaitable<void> {
    await (new EloquentLazyEagerLoadingTest())->run();
}
