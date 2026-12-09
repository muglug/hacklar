namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Database\LazyLoadingViolationException;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentStrictLoadingTest.php.
 *
 * The test_model1/2/3 tables are the fixtures DbtSlModel1, DbtSlModel2 and
 * DbtSlModel3 over an in-memory SQLite database. Each test turns on
 * Model::preventLazyLoading() and turns it off when it ends.
 *
 * Hack-forced differences:
 * - Laravel's lazy property access ($model->modelTwos) is
 *   getRelationValue() with the relation label; the generated relation
 *   methods build an explicit query and never count as lazy loads.
 * - get(['id']) is select(#id); the unselected number column reads as
 *   null only through the raw attributes, as the field is typed int.
 * - The violation callback receives the model and relation name; the
 *   test records them where Laravel fakes an event.
 * - The overridden handler is a subclass of the fixture model.
 * - make() with a local $preventsLazyLoading is the public property set on
 *   the new model; push() onto the relation is setRelation().
 */
final class EloquentStrictLoadingTest extends TestCase {
    private static ?(nonnull, string) $violation = null;

    public async function testStrictModeThrowsAnExceptionOnLazyLoading(
    ): Awaitable<void> {
        $db = await self::strict();
        await Models\DbtSlModel1::create($db, shape());
        await Models\DbtSlModel1::create($db, shape());
        $models = await Models\DbtSlModel1::query($db)->get();

        await self::expectViolation(
            () ==> $models[0]->getRelationValue(
                Models\DbtSlModel1Relations::modelTwos,
            ),
        );
    }

    public async function testStrictModeDoesntThrowAnExceptionOnLazyLoadingWithSingleModel(
    ): Awaitable<void> {
        $db = await self::strict();
        await Models\DbtSlModel1::create($db, shape());
        $models = await Models\DbtSlModel1::query($db)->get();

        self::assertSame(
            vec[],
            await self::lenient(
                () ==> $models[0]->getRelationValue(
                    Models\DbtSlModel1Relations::modelTwos,
                ),
            ),
        );
    }

    public async function testStrictModeDoesntThrowAnExceptionOnAttributes(
    ): Awaitable<void> {
        $db = await self::strict();
        await Models\DbtSlModel1::create($db, shape());
        $models = await self::lenient(
            () ==> Models\DbtSlModel1::query($db)->select(#id)->get(),
        );

        self::assertNull($models[0]->getAttributes()['number'] ?? null);
    }

    public async function testStrictModeDoesntThrowAnExceptionOnEagerLoading(
    ): Awaitable<void> {
        $db = await self::strict();
        await Models\DbtSlModel1::create($db, shape());
        await Models\DbtSlModel1::create($db, shape());
        $models = await Models\DbtSlModel1::query($db)
            ->with(Models\DbtSlModel1Relations::modelTwos)
            ->get();

        self::assertSame(
            vec[],
            await self::lenient(
                () ==> $models[0]->getRelationValue(
                    Models\DbtSlModel1Relations::modelTwos,
                ),
            ),
        );
    }

    public async function testStrictModeDoesntThrowAnExceptionOnLazyEagerLoading(
    ): Awaitable<void> {
        $db = await self::strict();
        await Models\DbtSlModel1::create($db, shape());
        await Models\DbtSlModel1::create($db, shape());
        $models = await Models\DbtSlModel1::query($db)->get();
        await (new \Illuminate\Database\Eloquent\Collection($models))
            ->load(Models\DbtSlModel1Relations::modelTwos);

        self::assertSame(
            vec[],
            await self::lenient(
                () ==> $models[0]->getRelationValue(
                    Models\DbtSlModel1Relations::modelTwos,
                ),
            ),
        );
    }

    public async function testStrictModeDoesntThrowAnExceptionOnSingleModelLoading(
    ): Awaitable<void> {
        $db = await self::strict();
        $model = await Models\DbtSlModel1::create($db, shape());
        $model = await Models\DbtSlModel1::findOrFail($db, $model->id);

        self::assertSame(
            vec[],
            await self::lenient(
                () ==> $model->getRelationValue(
                    Models\DbtSlModel1Relations::modelTwos,
                ),
            ),
        );
    }

    public async function testStrictModeThrowsAnExceptionOnLazyLoadingInRelations(
    ): Awaitable<void> {
        $db = await self::strict();
        $model1 = await Models\DbtSlModel1::create($db, shape());
        await Models\DbtSlModel2::create(
            $db,
            shape('model_1_id' => $model1->id),
        );
        await Models\DbtSlModel2::create(
            $db,
            shape('model_1_id' => $model1->id),
        );
        $models = await Models\DbtSlModel1::query($db)
            ->with(Models\DbtSlModel1Relations::modelTwos)
            ->get();
        $twos = $models[0]->getRelation(Models\DbtSlModel1Relations::modelTwos);

        await self::expectViolation(
            () ==> $twos[0]->getRelationValue(
                Models\DbtSlModel2Relations::modelThrees,
            ),
        );
    }

    public async function testStrictModeWithCustomCallbackOnLazyLoading(
    ): Awaitable<void> {
        $db = await self::strict();
        self::$violation = null;
        Model::handleLazyLoadingViolationUsing(
            ($model, $key) ==> {
                self::$violation = tuple($model, $key);
            },
        );
        try {
            await Models\DbtSlModel1::create($db, shape());
            await Models\DbtSlModel1::create($db, shape());
            $models = await Models\DbtSlModel1::query($db)->get();
            await $models[0]->getRelationValue(
                Models\DbtSlModel1Relations::modelTwos,
            );
        } finally {
            Model::handleLazyLoadingViolationUsing(null);
            Model::preventLazyLoading(false);
        }

        $violation = self::$violation;
        self::assertNotNull($violation);
        self::assertTrue(($violation[0] ?? null) is Models\DbtSlModel1);
        self::assertSame('modelTwos', $violation[1] ?? null);
    }

    public async function testStrictModeWithOverriddenHandlerOnLazyLoading(
    ): Awaitable<void> {
        $db = await self::strict();
        await SlModelWithCustomHandler::create($db, shape());
        await SlModelWithCustomHandler::create($db, shape());
        $models = await SlModelWithCustomHandler::query($db)->get();

        $message = null;
        try {
            await $models[0]->getRelationValue(
                Models\DbtSlModel1Relations::modelTwos,
            );
        } catch (\RuntimeException $e) {
            $message = $e->getMessage();
        } finally {
            Model::preventLazyLoading(false);
        }
        self::assertSame('Violated modelTwos', $message);
    }

    public async function testStrictModeDoesntThrowAnExceptionOnManuallyMadeModel(
    ): Awaitable<void> {
        $db = await self::strict();
        $model1 = new Models\DbtSlModel1($db);
        $model1->preventsLazyLoading = true;
        $model2 = new Models\DbtSlModel2($db);
        $model1->setRelation(
            Models\DbtSlModel1Relations::modelTwos,
            vec[$model2],
        );

        self::assertSame(
            vec[$model2],
            await self::lenient(
                () ==> $model1->getRelationValue(
                    Models\DbtSlModel1Relations::modelTwos,
                ),
            ),
        );
    }

    public async function testStrictModeDoesntThrowAnExceptionOnRecentlyCreatedModel(
    ): Awaitable<void> {
        $db = await self::strict();
        $model1 = await Models\DbtSlModel1::create($db, shape());

        self::assertSame(
            vec[],
            await self::lenient(
                () ==> $model1->getRelationValue(
                    Models\DbtSlModel1Relations::modelTwos,
                ),
            ),
        );
    }

    public async function testStrictModeThrowsAnExceptionOnLazyLoadingWithCursor(
    ): Awaitable<void> {
        $db = await self::strict();
        await Models\DbtSlModel1::create($db, shape());

        await self::expectViolation(async () ==> {
            foreach (Models\DbtSlModel1::query($db)->cursor() await as $model) {
                await $model->getRelationValue(
                    Models\DbtSlModel1Relations::modelTwos,
                );
            }
        });
    }

    private static async function strict(
    ): Awaitable<\Illuminate\Database\Connection> {
        $db = await integration_database();
        Model::preventLazyLoading();
        return $db;
    }

    private static async function lenient<T>(
        (function(): Awaitable<T>) $action,
    ): Awaitable<T> {
        try {
            return await $action();
        } finally {
            Model::preventLazyLoading(false);
        }
    }

    private static async function expectViolation<T>(
        (function(): Awaitable<T>) $action,
    ): Awaitable<void> {
        $message = null;
        try {
            await $action();
        } catch (LazyLoadingViolationException $e) {
            $message = $e->getMessage();
        } finally {
            Model::preventLazyLoading(false);
        }
        self::assertTrue(
            $message is nonnull &&
                Str\contains($message, 'Attempted to lazy load'),
        );
    }
}

final class SlModelWithCustomHandler extends Models\DbtSlModel1 {
    <<__Override>>
    protected function handleLazyLoadingViolation(string $key): void {
        throw new \RuntimeException('Violated '.$key);
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_strict_loading_test(
): Awaitable<void> {
    await (new EloquentStrictLoadingTest())->run();
}
