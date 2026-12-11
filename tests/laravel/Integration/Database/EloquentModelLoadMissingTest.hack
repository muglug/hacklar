namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Collection as EloquentCollection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentModelLoadMissingTest.php.
 *
 * The posts and comments tables become the fixtures DbtLmPost and
 * DbtLmComment over an in-memory SQLite database; 'comments.parent' and
 * 'firstComment.parent' are nested relation labels.
 *
 * Left out:
 * - The users and comment_mentions_users tables and Comment's content()
 *   accessor, which looks mentioned users up through mentionsUsers:
 *   accessors are a typed attributeAccessors() table here and are not read
 *   while eager loading, so testLoadMissingNoUnnecessaryAttributeMutatorAccess
 *   keeps its query count without them.
 */
final class EloquentModelLoadMissingTest extends TestCase {
    public async function testLoadMissing(): Awaitable<void> {
        $db = await self::seed();
        $post = await Models\DbtLmPost::query($db)
            ->with(#comments)
            ->firstOrFail();

        $db->enableQueryLog();

        await $post->loadMissingEager(
            Models\DbtLmPost::relation(#comments)->with(
                Models\DbtLmComment::relation(#parent),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertTrue(
            $post->getRelation(#comments)[0]
                ->relationLoaded(#parent),
        );
    }

    public async function testLoadMissingNoUnnecessaryAttributeMutatorAccess(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts =
            new EloquentCollection(await Models\DbtLmPost::query($db)->get());

        $db->enableQueryLog();

        await $posts->loadMissingEager(
            Models\DbtLmPost::relation(#firstComment)->with(
                Models\DbtLmComment::relation(#parent),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        await Models\DbtLmPost::create(shape(), $db);
        await Models\DbtLmComment::create(
            shape(
                'parent_id' => null,
                'post_id' => 1,
                'content' => 'Hello <u:1> <u:2>',
            ),
            $db,
        );
        await Models\DbtLmComment::create(
            shape('parent_id' => 1, 'post_id' => 1),
            $db,
        );
        await (await Models\DbtLmPost::query($db)->firstOrFail())
            ->update(shape('first_comment_id' => 1));
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_model_load_missing_test(
): Awaitable<void> {
    await (new EloquentModelLoadMissingTest())->run();
}
