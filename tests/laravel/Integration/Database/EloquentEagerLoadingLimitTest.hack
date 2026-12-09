namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework
 * tests/Integration/Database/EloquentEagerLoadingLimitTest.php.
 *
 * Hack-forced differences:
 * - The users and posts are the relation fixtures RelUser and RelPost over
 *   an in-memory SQLite database; a constrained eager load is
 *   RelUser::relation(#posts)->constrain(...), Laravel's
 *   with(['posts' => fn($query) => ...]), whose callback gets the related
 *   query, not the relation.
 * - The posts have no timestamps, so latest() orders by the key.
 * - The has-many loader turns the constraint's limit into a per-parent
 *   group limit, as Laravel's HasOneOrMany::limit() does while eager
 *   loading.
 *
 * Left out:
 * - testBelongsToMany, testHasManyThrough and the comments cases: the
 *   generated pivot and through loaders read the pivot rows in a separate
 *   query, so a constraint narrows the related query as a whole and its
 *   limit is not per parent.
 */
final class EloquentEagerLoadingLimitTest extends TestCase {
    public async function testHasMany(): Awaitable<void> {
        $db = await self::seeded();
        $posts = Models\RelUser::relation(#posts);
        $users = await Models\RelUser::query($db)
            ->withEager(
                $posts->constrain($query ==> $query->latest(#id)->limit(2)),
            )
            ->orderBy(#id)
            ->get();

        self::assertSame(
            vec[3, 2],
            Vec\map($users[0]->getRelation(#posts), $post ==> $post->id),
        );
        self::assertSame(
            vec[6, 5],
            Vec\map($users[1]->getRelation(#posts), $post ==> $post->id),
        );
        self::assertFalse(
            \HH\Lib\C\contains_key(
                $users[0]->getRelation(#posts)[0]->getAttributes(),
                'laravel_row',
            ),
        );
    }

    public async function testHasManyWithOffset(): Awaitable<void> {
        $db = await self::seeded();
        $posts = Models\RelUser::relation(#posts);
        $users = await Models\RelUser::query($db)
            ->withEager(
                $posts->constrain(
                    $query ==> $query->latest(#id)->limit(2)->offset(1),
                ),
            )
            ->orderBy(#id)
            ->get();

        self::assertSame(
            vec[2, 1],
            Vec\map($users[0]->getRelation(#posts), $post ==> $post->id),
        );
        self::assertSame(
            vec[5, 4],
            Vec\map($users[1]->getRelation(#posts), $post ==> $post->id),
        );
    }

    private static async function seeded(): Awaitable<Connection> {
        $db = await \Hacklar\Test\Laravel\Database\relation_database();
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
        foreach (vec[1, 2, 3, 4, 5, 6] as $id)
            await Models\RelPost::create(
                shape(
                    'id' => $id,
                    'user_id' => $id <= 3 ? 1 : 2,
                    'title' => 'Post',
                ),
                $db,
            );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_eager_loading_limit_test(
): Awaitable<void> {
    await (new EloquentEagerLoadingLimitTest())->run();
}
