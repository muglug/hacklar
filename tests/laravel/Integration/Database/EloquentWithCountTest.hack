namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Comparison;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Collection as EloquentCollection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentWithCountTest.php.
 *
 * Model1 to Model4 become the fixtures DbtOne to DbtFour over an
 * in-memory SQLite database; their boot() global scopes are registered in
 * setUp(). withCount() takes relation labels, and a constrained count is
 * the label's count() with a scope callback.
 *
 * Left out:
 * - testGlobalScopes' allFours(): a relation defined as another relation
 *   without global scopes is not generated; the scoped count is kept.
 * - testSortingScopes: it inspects the builder's orders and raw order
 *   bindings, which the typed builder keeps private.
 * - Model2's $withCount = ['threes'] default: generated models have no
 *   default aggregate list.
 */
final class EloquentWithCountTest extends TestCase {
    private static bool $scoped = false;

    <<__Override>>
    protected function setUp(): void {
        if (self::$scoped) return;
        self::$scoped = true;
        Models\DbtTwo::addGlobalScope('app', $builder ==> {
            $builder->latest(#id);
        });
        Models\DbtThree::addGlobalScope('app', $builder ==> {
            $builder->where(#id, 0, Comparison::GT);
        });
        Models\DbtFour::addGlobalScope('app', $builder ==> {
            $builder->where(#id, 1, Comparison::GT);
        });
    }

    public async function testItBasic(): Awaitable<void> {
        $db = await integration_database();
        $one = await Models\DbtOne::create($db, shape());
        $two = await $one->twos()->create(shape());
        await $two->threes()->create(shape());

        $results = await Models\DbtOne::query($db)
            ->withAggregate(
                Models\DbtOneRelations::twos->count(
                    null,
                    $query ==> $query->where(#id, 1, Comparison::GTE),
                ),
            )
            ->get();

        self::assertEquals(
            vec[dict['id' => 1, 'twos_count' => 1]],
            Vec\map($results, $model ==> $model->toArray()),
        );
    }

    public async function testGlobalScopes(): Awaitable<void> {
        $db = await integration_database();
        $one = await Models\DbtOne::create($db, shape());
        await $one->fours()->create(shape());

        $result = await Models\DbtOne::query($db)
            ->withCount(Models\DbtOneRelations::fours)
            ->firstOrFail();
        self::assertSame(
            0,
            $result->getAggregate(Models\DbtOneRelations::fours->count()),
        );
    }

    public async function testWithExists(): Awaitable<void> {
        $db = await integration_database();
        await (await Models\DbtOne::create($db, shape()))->twos()
            ->create(shape());
        await Models\DbtOne::create($db, shape());

        $exists = Models\DbtOneRelations::twos->exists();
        self::assertSame(
            vec[true, false],
            Vec\map(
                await Models\DbtOne::query($db)
                    ->withExists(Models\DbtOneRelations::twos)
                    ->orderBy(#id)
                    ->get(),
                $model ==> $model->getAggregate($exists),
            ),
        );

        $loaded = new EloquentCollection(
            await Models\DbtOne::query($db)->orderBy(#id)->get(),
        );
        await $loaded->loadExists(Models\DbtOneRelations::twos);
        self::assertSame(
            vec[true, false],
            Vec\map($loaded->all(), $model ==> $model->getAggregate($exists)),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_with_count_test(): Awaitable<void> {
    await (new EloquentWithCountTest())->run();
}
