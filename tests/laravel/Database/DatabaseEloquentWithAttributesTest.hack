namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\Integration\Database\EloquentMorphLazyEagerLoadingTest as Fixtures
;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentWithAttributesTest.php
 * and DatabaseEloquentWithAttributesPendingTest.php.
 *
 * Hack-forced differences:
 * - The model is the generated Users over an in-memory SQLite database.
 *   withAttributes() takes one column label and its typed value per call;
 *   Laravel takes an array or a name and value, including columns the
 *   table lacks ("a key").
 * - The where clause is checked in the compiled SQL; Laravel inspects the
 *   builder's wheres array, which has no counterpart here.
 * - The pending values are stored as their columns write them, so the
 *   attribute mutator and cast cases (testAddsWithCasts and
 *   testAddsWithCastsViaDb) are left out.
 * - testGivenAttributesTakePrecedence is an addition: the typed makers take
 *   the insert row, whose values win over the pending ones, as Laravel's
 *   newModelInstance() merges them.
 */
final class DatabaseEloquentWithAttributesTest extends TestCase {
    public async function testAddsAttributes(): Awaitable<void> {
        $db = await Fixtures::database();
        $query = Models\Users::query($db)->withAttributes(#bio, 'the value');

        $model = $query->newModelInstance();

        self::assertSame('the value', $model->bio);
    }

    public async function testAddsWheres(): Awaitable<void> {
        $db = await Fixtures::database();
        $query = Models\Users::query($db)->withAttributes(#bio, 'the value');

        self::assertSame(
            Models\Users::query($db)->where(#bio, 'the value')->toRawSql(),
            $query->toRawSql(),
        );
        self::assertTrue(Str\contains($query->toRawSql(), "= 'the value'"));
    }

    public async function testDoesNotAddWheres(): Awaitable<void> {
        $db = await Fixtures::database();
        $query = Models\Users::query($db)
            ->withAttributes(#bio, 'the value', false);

        self::assertSame(
            Models\Users::query($db)->toRawSql(),
            $query->toRawSql(),
        );
        self::assertSame('the value', $query->newModelInstance()->bio);
    }

    public async function testCreateAddsAttributesViaDb(): Awaitable<void> {
        $db = await Fixtures::database();
        await Models\Users::query($db)
            ->withAttributes(#bio, 'pending', false)
            ->withAttributes(#score, 7, false)
            ->create(
                shape('id' => 2, 'name' => 'B', 'email' => 'b@example.test'),
            );

        $model = await Models\Users::query($db)->where(#id, 2)->firstOrFail();

        self::assertSame('pending', $model->bio);
        self::assertSame(7, $model->score);
    }

    public async function testGivenAttributesTakePrecedence(): Awaitable<void> {
        $db = await Fixtures::database();
        $model = Models\Users::query($db)
            ->withAttributes(#bio, 'pending', false)
            ->make(shape(
                'id' => 2,
                'name' => 'B',
                'email' => 'b@example.test',
                'bio' => 'given',
            ));

        self::assertSame('given', $model->bio);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_with_attributes_test(
): Awaitable<void> {
    await (new DatabaseEloquentWithAttributesTest())->run();
}
