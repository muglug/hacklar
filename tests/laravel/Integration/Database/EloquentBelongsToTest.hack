namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use function Hacklar\Test\Laravel\Database\relation_database;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentBelongsToTest.php.
 *
 * The self-referencing user becomes the fixture RelPost and its belongsTo
 * RelUser over an in-memory SQLite database. is() takes the related model
 * type, so the candidate is a RelUser or null.
 *
 * Left out:
 * - testParentIsNotModelWithAnotherConnection: setConnection() resolves the named
 *   connection, and these tests have no connection resolver.
 * - testHasSelf, testHasSelfCustomOwnerKey: the fixture has no
 *   self-referencing relation.
 * - testAssociateWithIdUnsetsLoadedRelation, testNullParentIsNotModel:
 *   dissociate() needs a nullable foreign key; the fixture's is NOT NULL.
 * - testParentIsNotModelWithAnotherTable: generated models fix their table.
 */
final class EloquentBelongsToTest extends TestCase {
    public async function testAssociateWithModel(): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\RelUser::query($db)->firstOrFail();
        $post = new Models\RelPost(
            $db,
            shape('id' => 2, 'user_id' => 0, 'title' => 'New'),
        );

        $post->user()->associate($user);

        self::assertSame(1, $post->user_id);
        self::assertSame(
            $user,
            $post->getRelation(Models\RelPostRelations::user),
        );
    }

    public async function testParentIsNotNull(): Awaitable<void> {
        $db = await self::seed();
        $child = await Models\RelPost::query($db)->firstOrFail();

        self::assertFalse($child->user()->is(null));
        self::assertTrue($child->user()->isNot(null));
    }

    public async function testParentIsModel(): Awaitable<void> {
        $db = await self::seed();
        $child = await Models\RelPost::query($db)->firstOrFail();
        $parent = await Models\RelUser::query($db)->firstOrFail();

        self::assertTrue($child->user()->is($parent));
        self::assertFalse($child->user()->isNot($parent));
    }

    public async function testParentIsNotAnotherModel(): Awaitable<void> {
        $db = await self::seed();
        $child = await Models\RelPost::query($db)->firstOrFail();
        $parent = new Models\RelUser($db, shape(
            'id' => 3,
            'email' => 'other@laravel.com',
            'country_id' => 0,
            'position_id' => 0,
        ));

        self::assertFalse($child->user()->is($parent));
        self::assertTrue($child->user()->isNot($parent));
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await relation_database();
        $user = await Models\RelUser::create(
            shape(
                'id' => 1,
                'email' => 'taylor@laravel.com',
                'country_id' => 0,
                'position_id' => 0,
            ),
            $db,
        );
        await $user->posts()->create(shape('id' => 1, 'title' => 'A'));
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_belongs_to_test(): Awaitable<void> {
    await (new EloquentBelongsToTest())->run();
}
