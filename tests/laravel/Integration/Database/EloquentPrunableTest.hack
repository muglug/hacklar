namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Comparison;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\{Builder, Prunable};

/**
 * Port of laravel/framework tests/Integration/Database/EloquentPrunableTest.php.
 *
 * Hack-forced differences:
 * - The prunable models subclass the generated fixture models
 *   (ElePrunable, EleSoftPrunable); their prunable() returns the typed
 *   generated query.
 * - Generated queries hydrate the generated class, so a custom prune is
 *   pruneRecord(), which receives each record; Laravel calls prune() on
 *   records of the subclass.
 * - ModelsPruned is counted through pruneAll()'s callback, which receives
 *   the running total after each chunk (model:prune dispatches the event
 *   from it), instead of Event::fake().
 * - A record whose pruning throws stops pruneAll() with the exception;
 *   Laravel reports it to the exception handler and carries on, so
 *   testPruneWithExceptionAtOneOfModels asserts the propagated exception.
 * - The tables hold 500 rows in chunks of 100 where Laravel uses 5000 in
 *   chunks of 1000, keeping the same number of chunks.
 */
final class EloquentPrunableTest extends TestCase {
    public async function testPrunableMethodMustBeImplemented(
    ): Awaitable<void> {
        $db = await eloquent_database();
        await self::assertThrowsAsync(
            \LogicException::class,
            () ==>
                (new PrunableTestModelMissingPrunableMethod($db))->pruneAll(),
            'Please implement the prunable method on your model.',
        );
    }

    public async function testPrunesRecords(): Awaitable<void> {
        $db = await eloquent_database();
        await self::seed($db);
        $events = new \HH\Lib\Ref(vec<int>[]);
        $count = await (new PrunableTestModel($db))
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
        $count = await (new PrunableSoftDeleteTestModel($db))
            ->pruneAll(100, async $total ==> {
                $events->value[] = $total;
            });
        self::assertSame(300, $count);
        self::assertSame(0, await Models\EleSoftPrunable::query($db)->count());
        self::assertSame(
            200,
            await Models\EleSoftPrunable::query($db)->withTrashed()->count(),
        );
        self::assertSame(
            0,
            await Models\EleSoftPrunable::query($db)->withTrashed(false)
                ->count(),
        );
        self::assertCount(3, $events->value);
    }

    public async function testPruneWithCustomPruneMethod(): Awaitable<void> {
        $db = await eloquent_database();
        await self::seed($db);
        $events = new \HH\Lib\Ref(vec<int>[]);
        $count = await (new PrunableWithCustomPruneMethodTestModel($db))
            ->pruneAll(1000, async $total ==> {
                $events->value[] = $total;
            });
        self::assertSame(100, $count);
        self::assertSame(
            1,
            (await Models\ElePrunable::query($db)->orderBy(#id)->first())
                ?->pruned,
        );
        self::assertSame(
            0,
            (
                await Models\ElePrunable::query($db)
                    ->orderBy(#id, \Hacklar\Direction::DESC)
                    ->first()
            )?->pruned,
        );
        self::assertSame(500, await Models\ElePrunable::query($db)->count());
        self::assertCount(1, $events->value);
    }

    public async function testPruneWithExceptionAtOneOfModels(
    ): Awaitable<void> {
        $db = await eloquent_database();
        await self::seed($db);
        $model = new PrunableWithException($db);
        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $model->pruneAll(),
            'foo bar',
        );
        self::assertSame(49, $model->prunedCount);
    }

    private static async function seed(Connection $db): Awaitable<void> {
        await Models\ElePrunable::insertMany(
            Vec\map(
                Vec\range(1, 500),
                $id ==> shape('id' => $id, 'name' => 'foo'),
            ),
            $db,
        );
    }
}

final class PrunableTestModel extends Models\ElePrunable {
    use Prunable<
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

final class PrunableSoftDeleteTestModel extends Models\EleSoftPrunable {
    use Prunable<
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

final class PrunableWithCustomPruneMethodTestModel extends Models\ElePrunable {
    use Prunable<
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
            ->where(#id, 100, Comparison::LTE);
    }

    protected async function pruneRecord(
        Models\ElePrunable $model,
    ): Awaitable<void> {
        $model->forceFill(shape('pruned' => 1));
        await $model->save();
    }
}

final class PrunableWithException extends Models\ElePrunable {
    use Prunable<
        Models\ElePrunableFields,
        Models\ElePrunable,
        Models\ElePrunableRelations,
    >;

    public int $prunedCount = 0;

    public function prunable(): Builder<
        Models\ElePrunableFields,
        Models\ElePrunable,
        Models\ElePrunableRelations,
    > {
        return Models\ElePrunable::query($this->getConnection())
            ->where(#id, 100, Comparison::LTE);
    }

    protected async function pruneRecord(
        Models\ElePrunable $model,
    ): Awaitable<void> {
        if ($model->id === 50) throw new \Exception('foo bar');
        $this->prunedCount++;
    }
}

final class PrunableTestModelMissingPrunableMethod extends Models\ElePrunable {
    use Prunable<
        Models\ElePrunableFields,
        Models\ElePrunable,
        Models\ElePrunableRelations,
    >;
}

<<__EntryPoint>>
async function laravel_database_eloquent_prunable_test(): Awaitable<void> {
    await (new EloquentPrunableTest())->run();
}
