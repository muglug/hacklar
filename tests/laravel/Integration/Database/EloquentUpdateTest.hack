namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentUpdateTest.php.
 *
 * The four test models become the fixtures DbtUpdate1 to DbtUpdate4 over an
 * in-memory SQLite database. Columns are labels (#title) and updates take
 * the model's typed update shape; incrementEach() takes (field, amount)
 * pairs.
 *
 * Hack-forced differences:
 * - testUpdatedAtWithJoins: the update shape holds the model's own fields,
 *   so the qualified 'test_model2.name' key becomes the plain field.
 * - testIncrementEachOnModelInstanceUpdatesTimestamps: there is no time
 *   travel, so the row starts with an old updated_at instead.
 * - testIncrementSyncsPrevious compares the previous value loosely: the
 *   original is the stored row, which HHVM's PDO returns as strings.
 *
 * Left out:
 * - testIncrementCastsExtraAttributes: increment() takes no extra
 *   attributes to fill alongside the step.
 */
final class EloquentUpdateTest extends TestCase {
    public async function testBasicUpdate(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtUpdate1::create(
            $db,
            shape('name' => 'x', 'title' => 'Ms.'),
        );

        await Models\DbtUpdate1::query($db)->where(#title, 'Ms.')->delete();

        self::assertCount(0, await Models\DbtUpdate1::query($db)->get());
    }

    public async function testUpdateWithLimitsAndOrders(): Awaitable<void> {
        $db = await integration_database();
        for ($i = 1; $i <= 10; $i++) {
            await Models\DbtUpdate1::create($db, shape());
        }

        await Models\DbtUpdate1::query($db)
            ->latest(#id)
            ->limit(3)
            ->update(shape('title' => 'Dr.'));

        self::assertSame(
            'Dr.',
            (await Models\DbtUpdate1::query($db)->findOrFail(8))->title,
        );
        self::assertNotSame(
            'Dr.',
            (await Models\DbtUpdate1::query($db)->findOrFail(7))->title,
        );
    }

    public async function testUpdatedAtWithJoins(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtUpdate1::create(
            $db,
            shape('name' => 'Abdul', 'title' => 'Mr.'),
        );
        await Models\DbtUpdate2::create($db, shape('name' => 'x'));

        await Models\DbtUpdate2::query($db)
            ->join(
                Models\DbtUpdate1::query($db),
                $join ==> $join->on(#id, #id)->where(#title, 'Mr.'),
            )
            ->update(shape('name' => 'Abdul', 'job' => 'Engineer'));

        $record = await Models\DbtUpdate2::query($db)->findOrFail(1);
        self::assertSame(
            'Engineer: Abdul',
            ($record->job ?? '').': '.$record->name,
        );
    }

    public async function testTouchQualifiesUpdatedAtColumnOnQueriesWithJoins(
    ): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtUpdate2::query($db)->forceCreate(
            shape('name' => 'x', 'updated_at' => '2000-01-01 00:00:00'),
        );
        await Models\DbtUpdate3::query($db)->forceCreate(
            shape('counter' => 1, 'updated_at' => '2000-01-01 00:00:00'),
        );

        $affected = await Models\DbtUpdate2::query($db)
            ->join(Models\DbtUpdate3::query($db), $join ==> $join->on(#id, #id))
            ->touch();

        self::assertSame(1, $affected);
        self::assertNotSame(
            '2000-01-01 00:00:00',
            (await Models\DbtUpdate2::query($db)->findOrFail(1))->updated_at,
        );
        self::assertSame(
            '2000-01-01 00:00:00',
            (await Models\DbtUpdate3::query($db)->findOrFail(1))->updated_at,
        );
    }

    public async function testSoftDeleteWithJoins(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtUpdate1::create(
            $db,
            shape('name' => 'x', 'title' => 'Mr.'),
        );
        await Models\DbtUpdate2::create($db, shape('name' => 'x'));

        await Models\DbtUpdate2::query($db)
            ->join(
                Models\DbtUpdate1::query($db),
                $join ==> $join->on(#id, #id)->where(#title, 'Mr.'),
            )
            ->delete();

        self::assertCount(0, await Models\DbtUpdate2::query($db)->get());
    }

    public async function testIncrement(): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtUpdate3::create($db, shape('counter' => 0));
        $deleted = await Models\DbtUpdate3::create($db, shape('counter' => 0));
        await $deleted->delete();

        await Models\DbtUpdate3::query($db)->increment(#counter);

        $models = await Models\DbtUpdate3::query($db)
            ->withoutGlobalScopes()
            ->orderBy(#id)
            ->get();
        self::assertSame(1, $models[0]->counter);
        self::assertSame(0, $models[1]->counter);
    }

    public async function testIncrementOrDecrementIgnoresGlobalScopes(
    ): Awaitable<void> {
        $db = await integration_database();
        $deletedModel =
            await Models\DbtUpdate3::create($db, shape('counter' => 0));
        await $deletedModel->delete();

        await $deletedModel->increment(#counter);
        self::assertSame(1, $deletedModel->counter);

        self::assertSame(1, (await $deletedModel->fresh())?->counter);

        await $deletedModel->decrement(#counter);
        self::assertSame(0, (await $deletedModel->fresh())?->counter);
    }

    public async function testUpdateSyncsPrevious(): Awaitable<void> {
        $db = await integration_database();
        $model = await Models\DbtUpdate1::create(
            $db,
            shape('name' => 'x', 'title' => 'Ms.'),
        );

        await $model->update(shape('title' => 'Dr.'));

        self::assertSame('Dr.', $model->title);
        self::assertSame('Dr.', $model->getOriginal(#title));
        self::assertSame(dict['title' => 'Dr.'], $model->getChanges());
        self::assertSame(dict['title' => 'Ms.'], $model->getPrevious());
    }

    public async function testSaveSyncsPrevious(): Awaitable<void> {
        $db = await integration_database();
        $model = await Models\DbtUpdate1::create(
            $db,
            shape('name' => 'x', 'title' => 'Ms.'),
        );

        $model->title = 'Dr.';
        await $model->save();

        self::assertSame('Dr.', $model->title);
        self::assertSame('Dr.', $model->getOriginal(#title));
        self::assertSame(dict['title' => 'Dr.'], $model->getChanges());
        self::assertSame(dict['title' => 'Ms.'], $model->getPrevious());
    }

    public async function testIncrementSyncsPrevious(): Awaitable<void> {
        $db = await integration_database();
        $model = await Models\DbtUpdate3::create($db, shape('counter' => 0));

        await $model->increment(#counter);

        self::assertSame(1, $model->counter);
        self::assertSame(dict['counter' => 1], $model->getChanges());
        // The original comes from the stored row, which HHVM's PDO driver
        // returns as a string.
        self::assertEquals(dict['counter' => 0], $model->getPrevious());
    }

    public async function testIncrementEachOnModelInstanceOnlyAffectsThatRow(
    ): Awaitable<void> {
        $db = await integration_database();
        $post1 = await self::post($db, 10, 5);
        $post2 = await self::post($db, 50, 20);
        $post3 = await self::post($db, 100, 40);

        await $post1->incrementEach(vec[
            tuple(Models\DbtUpdate4Fields::views, 1),
            tuple(Models\DbtUpdate4Fields::likes, 2),
        ]);

        self::assertSame(11, $post1->views);
        self::assertSame(7, $post1->likes);
        self::assertSame(50, (await $post2->fresh())?->views);
        self::assertSame(20, (await $post2->fresh())?->likes);
        self::assertSame(100, (await $post3->fresh())?->views);
        self::assertSame(40, (await $post3->fresh())?->likes);
    }

    public async function testDecrementEachOnModelInstanceOnlyAffectsThatRow(
    ): Awaitable<void> {
        $db = await integration_database();
        $post1 = await self::post($db, 10, 5);
        $post2 = await self::post($db, 50, 20);

        await $post1->decrementEach(vec[
            tuple(Models\DbtUpdate4Fields::views, 3),
            tuple(Models\DbtUpdate4Fields::likes, 2),
        ]);

        self::assertSame(7, $post1->views);
        self::assertSame(3, $post1->likes);
        self::assertSame(50, (await $post2->fresh())?->views);
        self::assertSame(20, (await $post2->fresh())?->likes);
    }

    public async function testIncrementEachViaQueryBuilderStillAffectsAllMatchingRows(
    ): Awaitable<void> {
        $db = await integration_database();
        await self::post($db, 10, 5);
        await self::post($db, 50, 20);

        await Models\DbtUpdate4::query($db)->incrementEach(
            vec[tuple(Models\DbtUpdate4Fields::views, 1)],
        );

        self::assertSame(
            vec[11, 51],
            await Models\DbtUpdate4::query($db)->orderBy(#id)->pluck(#views),
        );
    }

    public async function testIncrementEachOnModelInstanceUpdatesTimestamps(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await Models\DbtUpdate4::query($db)->forceCreate(shape(
            'views' => 0,
            'likes' => 0,
            'updated_at' => '2000-01-01 00:00:00',
        ));

        await $post->incrementEach(
            vec[tuple(Models\DbtUpdate4Fields::views, 1)],
        );

        self::assertNotSame(
            '2000-01-01 00:00:00',
            (await $post->fresh())?->updated_at,
        );
    }

    public async function testIncrementEachOnSoftDeletedModelIgnoresGlobalScopes(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await self::post($db, 10, 5);
        await $post->delete();

        await $post->incrementEach(vec[
            tuple(Models\DbtUpdate4Fields::views, 1),
            tuple(Models\DbtUpdate4Fields::likes, 1),
        ]);

        self::assertSame(11, $post->views);
        self::assertSame(6, $post->likes);

        $fresh = await Models\DbtUpdate4::query($db)
            ->withTrashed()
            ->findOrFail($post->id);
        self::assertSame(11, $fresh->views);
        self::assertSame(6, $fresh->likes);
    }

    public async function testIncrementEachDoesNotResetUnrelatedDirtyAttributes(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await Models\DbtUpdate4::create(
            $db,
            shape('views' => 10, 'likes' => 5, 'name' => 'Original'),
        );

        $post->name = 'Changed';
        await $post->incrementEach(
            vec[tuple(Models\DbtUpdate4Fields::views, 1)],
        );

        self::assertTrue($post->isDirty('name'));
        self::assertSame('Changed', $post->name);
        self::assertFalse($post->isDirty('views'));
    }

    public async function testIncrementEachSyncsPrevious(): Awaitable<void> {
        $db = await integration_database();
        $post = await self::post($db, 10, 5);

        await $post->incrementEach(vec[
            tuple(Models\DbtUpdate4Fields::views, 1),
            tuple(Models\DbtUpdate4Fields::likes, 2),
        ]);

        self::assertSame(11, $post->views);
        self::assertSame(7, $post->likes);
        self::assertArrayHasKey('views', $post->getChanges());
        self::assertArrayHasKey('likes', $post->getChanges());
    }

    private static function post(
        Connection $db,
        int $views,
        int $likes,
    ): Awaitable<Models\DbtUpdate4> {
        return Models\DbtUpdate4::create(
            $db,
            shape('views' => $views, 'likes' => $likes),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_update_test(): Awaitable<void> {
    await (new EloquentUpdateTest())->run();
}
