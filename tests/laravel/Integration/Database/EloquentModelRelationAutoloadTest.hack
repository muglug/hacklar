namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\{Collection, Model};
use function Hacklar\Test\Laravel\Database\relation_database;

/**
 * Port of laravel/framework
 * tests/Integration/Database/EloquentModelRelationAutoloadTest.php.
 *
 * Hack-forced differences:
 * - The posts, comments and likes become the fixture RelUser, its posts
 *   and each post's user, over an in-memory SQLite database.
 * - Relations are read with getRelationValue() and their typed labels,
 *   Hack's stand-in for Laravel's dynamic relation properties, and the
 *   tests check that the sibling models' relations were loaded together
 *   where Laravel counts the query log.
 *
 * Left out:
 * - testRelationAutoloadWithSerialization: models are not PHP-serialized.
 * - The chaperone, circular, morph and factory cases: the fixtures have no
 *   such relations.
 */
final class EloquentModelRelationAutoloadTest extends TestCase {
    public async function testRelationAutoloadForCollection(): Awaitable<void> {
        $db = await self::seed();
        $users = await Models\RelUser::query($db)->orderBy(#id)->get();
        (new Collection($users))->withRelationshipAutoloading();

        $posts =
            await $users[0]->getRelationValue(Models\RelUserRelations::posts);
        self::assertCount(2, $posts);
        // Reading the first user's posts loaded the second user's too.
        self::assertTrue(
            $users[1]->relationLoaded(Models\RelUserRelations::posts),
        );
        self::assertCount(
            1,
            $users[1]->getRelation(Models\RelUserRelations::posts),
        );

        // The loaded posts autoload their own relations together.
        $author =
            await $posts[0]->getRelationValue(Models\RelPostRelations::user);
        self::assertSame(1, $author?->id);
        self::assertTrue(
            $posts[1]->relationLoaded(Models\RelPostRelations::user),
        );
    }

    public async function testRelationAutoloadForSingleModel(
    ): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\RelUser::query($db)->where(#id, 1)->firstOrFail();
        $user->withRelationshipAutoloading();
        self::assertTrue($user->hasRelationAutoloadCallback());

        $posts = await $user->getRelationValue(Models\RelUserRelations::posts);
        self::assertCount(2, $posts);
        await $posts[0]->getRelationValue(Models\RelPostRelations::user);
        self::assertTrue(
            $posts[1]->relationLoaded(Models\RelPostRelations::user),
        );
    }

    public async function testAutomaticallyEagerLoadRelationships(
    ): Awaitable<void> {
        $db = await self::seed();
        Model::automaticallyEagerLoadRelationships();
        try {
            self::assertTrue(Model::isAutomaticallyEagerLoadingRelationships());
            $users = await Models\RelUser::query($db)->orderBy(#id)->get();
            await $users[0]->getRelationValue(Models\RelUserRelations::posts);
            self::assertTrue(
                $users[1]->relationLoaded(Models\RelUserRelations::posts),
            );
        } finally {
            Model::automaticallyEagerLoadRelationships(false);
        }
        self::assertFalse(Model::isAutomaticallyEagerLoadingRelationships());
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await relation_database();
        foreach (vec[1, 2] as $id)
            await Models\RelUser::create(
                shape(
                    'id' => $id,
                    'email' => 'user'.$id.'@example.com',
                    'country_id' => 0,
                    'position_id' => 0,
                ),
                $db,
            );
        foreach (vec[tuple(1, 1), tuple(2, 1), tuple(3, 2)] as list($id, $user))
            await Models\RelPost::create(
                shape(
                    'id' => $id,
                    'user_id' => $user,
                    'title' => 'Post '.$id,
                ),
                $db,
            );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_model_relation_autoload_test(
): Awaitable<void> {
    await (new EloquentModelRelationAutoloadTest())->run();
}
