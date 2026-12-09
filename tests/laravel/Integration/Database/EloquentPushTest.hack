namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use function Hacklar\Test\Laravel\Database\relation_database;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentPushTest.php.
 *
 * Hack-forced differences:
 * - The users, posts and comments become the relation fixtures RelUser,
 *   its posts and each post's tags, loaded with the typed eager-load
 *   labels and read with getRelation(), where Laravel reads $user->posts.
 */
final class EloquentPushTest extends TestCase {
    public async function testPushMethodSavesTheRelationshipsRecursively(
    ): Awaitable<void> {
        $db = await relation_database();
        $user = await Models\RelUser::create(
            shape(
                'id' => 1,
                'email' => 'test@example.com',
                'country_id' => 0,
                'position_id' => 0,
            ),
            $db,
        );
        $post = await $user->posts()
            ->create(shape('id' => 1, 'title' => 'Test title'));
        await Models\RelTag::create(
            shape('id' => 1, 'name' => 'Test tag'),
            $db,
        );
        await $post->tags()->attach($db, keyset[1]);

        $user = await Models\RelUser::query($db)
            ->with(
                Models\RelUserRelations::posts->with(
                    Models\RelPostRelations::tags,
                ),
            )
            ->firstOrFail();
        $user->email = 'test1@example.com';
        $post = $user->getRelation(Models\RelUserRelations::posts)[0];
        $post->title = 'Test title 1';
        $tag = $post->getRelation(Models\RelPostRelations::tags)[0];
        $tag->name = 'Test tag 1';
        self::assertTrue(await $user->push());

        self::assertSame(1, await Models\RelUser::query($db)->count());
        self::assertSame(
            'test1@example.com',
            (await Models\RelUser::query($db)->firstOrFail())->email,
        );
        self::assertSame(1, await Models\RelPost::query($db)->count());
        self::assertSame(
            'Test title 1',
            (await Models\RelPost::query($db)->firstOrFail())->title,
        );
        self::assertSame(1, await Models\RelTag::query($db)->count());
        self::assertSame(
            'Test tag 1',
            (await Models\RelTag::query($db)->firstOrFail())->name,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_push_test(
): Awaitable<void> {
    await (new EloquentPushTest())->run();
}
