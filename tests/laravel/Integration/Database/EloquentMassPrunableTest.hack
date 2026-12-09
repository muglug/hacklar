namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Comparison;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\{Builder, MassPrunable};

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMassPrunableTest.php.
 *
 * As in EloquentPrunableTest: the models subclass the generated fixture
 * models, ModelsPruned is counted through pruneAll()'s callback, and the
 * tables hold 500 rows deleted 100 at a time where Laravel uses 5000 and
 * 1000, keeping the same number of chunks. Laravel's mass pruning must not
 * load models; the assertions on the event dispatcher's model events are
 * left out since the bulk delete has no model to dispatch for.
 */
final class EloquentMassPrunableTest extends TestCase {
    public async function testPrunableMethodMustBeImplemented(
    ): Awaitable<void> {
        $db = await eloquent_database();
        await self::assertThrowsAsync(
            \LogicException::class,
            () ==> (new MassPrunableTestModelMissingPrunableMethod($db))
                ->pruneAll(),
            'Please implement the prunable method on your model.',
        );
    }

    public async function testPrunesRecords(): Awaitable<void> {
        $db = await eloquent_database();
        await Models\ElePrunable::insertMany(
            Vec\map(
                Vec\range(1, 500),
                $id ==> shape('id' => $id, 'name' => 'foo'),
            ),
            $db,
        );
        $events = new \HH\Lib\Ref(vec<int>[]);
        $count = await (new MassPrunableTestModel($db))
            ->pruneAll(100, async $total ==> {
                $events->value[] = $total;
            });
        self::assertSame(150, $count);
        self::assertSame(350, await Models\ElePrunable::query($db)->count());
        self::assertSame(vec[100, 150], $events->value);
    }

    public async function testPrunesSoftDeletedRecords(): Awaitable<void> {
        $db = await eloquent_database();
        await Models\EleSoftPrunable::insertMany(
            Vec\map(
                Vec\range(1, 500),
                $id ==>
                    shape('id' => $id, 'deleted_at' => '2024-01-01 00:00:00'),
            ),
            $db,
        );
        $events = new \HH\Lib\Ref(vec<int>[]);
        $count = await (new MassPrunableSoftDeleteTestModel($db))
            ->pruneAll(100, async $total ==> {
                $events->value[] = $total;
            });
        self::assertSame(300, $count);
        self::assertSame(0, await Models\EleSoftPrunable::query($db)->count());
        self::assertSame(
            200,
            await Models\EleSoftPrunable::query($db)->withTrashed()->count(),
        );
        self::assertCount(3, $events->value);
    }
}

final class MassPrunableTestModel extends Models\ElePrunable {
    use MassPrunable<
        Models\ElePrunableFields,
        Models\ElePrunable,
        Models\ElePrunableRelations,
    >;

    public function prunable(): Builder<
        Models\ElePrunableFields,
        Models\ElePrunable,
        Models\ElePrunableRelations,
    > {
        return Models\ElePrunable::query($this->getConnection())
            ->where(#id, 150, Comparison::LTE);
    }
}

final class MassPrunableSoftDeleteTestModel extends Models\EleSoftPrunable {
    use MassPrunable<
        Models\EleSoftPrunableFields,
        Models\EleSoftPrunable,
        Models\EleSoftPrunableRelations,
    >;

    public function prunable(): Builder<
        Models\EleSoftPrunableFields,
        Models\EleSoftPrunable,
        Models\EleSoftPrunableRelations,
    > {
        return Models\EleSoftPrunable::query($this->getConnection())
            ->where(#id, 300, Comparison::LTE);
    }
}

final class MassPrunableTestModelMissingPrunableMethod
    extends Models\ElePrunable {
    use MassPrunable<
        Models\ElePrunableFields,
        Models\ElePrunable,
        Models\ElePrunableRelations,
    >;
}

<<__EntryPoint>>
async function laravel_database_eloquent_mass_prunable_test(): Awaitable<void> {
    await (new EloquentMassPrunableTest())->run();
}
