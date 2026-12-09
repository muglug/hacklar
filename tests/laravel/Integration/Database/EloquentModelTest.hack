namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Support\Str;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelTest.php.
 *
 * The test_model1, test_model2 and actions tables become the fixtures
 * DbtModel1, DbtModel2 and DbtAction over an in-memory SQLite database.
 *
 * Hack-forced differences:
 * - A timestamp column is a ?string field, so testUserCanUpdateNullableDate
 *   fills a formatted date and reads the date part of the cast value from
 *   toArray(), where Laravel fills a Carbon instance.
 * - The anonymous model class in testInsertRecordWithReservedWordFieldName
 *   is the fixture DbtAction, guarding id; newInstance()->create() is its
 *   query's create(), and the boolean is stored as 1.
 * - assertDatabaseHas becomes a query on the fixture, as these tests do not
 *   boot the application.
 *
 * Added:
 * - testQueryCreateBuildsTheQueriedSubclass: the query's create() and
 *   newModelInstance() use the query's model's newInstance(), as Laravel's
 *   do, so a subclass's query makes the subclass.
 * - testUnsetNullableAttributeReadsNull: an attribute the model never set
 *   reads null when its column is nullable, as Laravel's getAttribute
 *   returns null; a non-nullable one still fails.
 */
final class EloquentModelTest extends TestCase {
    public async function testUserCanUpdateNullableDate(): Awaitable<void> {
        $db = await integration_database();
        $user =
            await Models\DbtModel1::create($db, shape('nullable_date' => null));

        $now = (string)\date('Y-m-d H:i:s');
        $user->fill(shape('nullable_date' => $now));
        self::assertTrue($user->isDirty('nullable_date'));

        await $user->save();
        self::assertStringStartsWith(
            \HH\Lib\Str\slice($now, 0, 10),
            (string)($user->toArray()['nullable_date'] ?? null),
        );
    }

    public async function testAttributeChanges(): Awaitable<void> {
        $db = await integration_database();
        $originalName = Str::random();
        $user = await Models\DbtModel2::create(
            $db,
            shape('name' => $originalName, 'title' => Str::random()),
        );

        self::assertEmpty($user->getDirty());
        self::assertEmpty($user->getChanges());
        self::assertEmpty($user->getPrevious());
        self::assertFalse($user->isDirty());
        self::assertFalse($user->wasChanged());

        $overrideName = Str::random();
        $user->name = $overrideName;

        self::assertEquals(dict['name' => $overrideName], $user->getDirty());
        self::assertEmpty($user->getChanges());
        self::assertEmpty($user->getPrevious());
        self::assertTrue($user->isDirty());
        self::assertFalse($user->wasChanged());

        await $user->save();

        self::assertEmpty($user->getDirty());
        self::assertEquals(dict['name' => $overrideName], $user->getChanges());
        self::assertEquals(dict['name' => $originalName], $user->getPrevious());
        self::assertTrue($user->wasChanged());
        self::assertTrue($user->wasChanged('name'));
    }

    public async function testDiscardChanges(): Awaitable<void> {
        $db = await integration_database();
        $originalName = Str::random();
        $user = await Models\DbtModel2::create(
            $db,
            shape('name' => $originalName, 'title' => Str::random()),
        );

        self::assertEmpty($user->getDirty());
        self::assertEmpty($user->getChanges());
        self::assertEmpty($user->getPrevious());
        self::assertFalse($user->isDirty());
        self::assertFalse($user->wasChanged());

        $overrideName = Str::random();
        $user->name = $overrideName;

        self::assertEquals(dict['name' => $overrideName], $user->getDirty());
        self::assertEmpty($user->getChanges());
        self::assertEmpty($user->getPrevious());
        self::assertTrue($user->isDirty());
        self::assertFalse($user->wasChanged());
        self::assertSame($originalName, $user->getOriginal(#name));
        self::assertSame($overrideName, $user->getAttribute(#name));

        $user->discardChanges();

        self::assertEmpty($user->getDirty());
        self::assertEmpty($user->getChanges());
        self::assertEmpty($user->getPrevious());
        self::assertSame($originalName, $user->getOriginal(#name));
        self::assertSame($originalName, $user->getAttribute(#name));

        await $user->save();
        self::assertFalse($user->wasChanged());
        self::assertEmpty($user->getChanges());
        self::assertEmpty($user->getPrevious());
    }

    public async function testInsertRecordWithReservedWordFieldName(
    ): Awaitable<void> {
        $db = await integration_database();
        await Models\DbtAction::query($db)->create(shape(
            'label' => 'test',
            'start' => '2023-01-01 00:00:00',
            'end' => '2024-01-01 00:00:00',
            'analyze' => 1,
        ));

        self::assertSame(
            1,
            await Models\DbtAction::query($db)
                ->where(#label, 'test')
                ->where(#start, '2023-01-01 00:00:00')
                ->where(#end, '2024-01-01 00:00:00')
                ->where(#analyze, 1)
                ->count(),
        );
    }

    public async function testQueryCreateBuildsTheQueriedSubclass(
    ): Awaitable<void> {
        $db = await integration_database();
        $created = await SubclassedModel2::query($db)->create(
            shape('name' => 'a', 'title' => 'b'),
        );
        self::assertInstanceOf(SubclassedModel2::class, $created);
        self::assertTrue($created->exists);
        self::assertInstanceOf(
            SubclassedModel2::class,
            SubclassedModel2::query($db)->newModelInstance(),
        );
        self::assertInstanceOf(
            SubclassedModel2::class,
            await SubclassedModel2::query($db)
                ->firstOrCreate(shape('name' => 'c', 'title' => 'd')),
        );
    }

    public async function testUnsetNullableAttributeReadsNull(
    ): Awaitable<void> {
        $db = await integration_database();
        $model = new Models\DbtModel1($db);
        self::assertNull($model->getAttribute(#nullable_date));
        self::assertNull($model->getOriginal(#nullable_date));
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $model->getAttribute(#id),
        );
    }
}

final class SubclassedModel2 extends Models\DbtModel2 {}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_test(): Awaitable<void> {
    await (new EloquentModelTest())->run();
}
