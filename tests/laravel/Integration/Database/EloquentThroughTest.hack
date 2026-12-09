namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Relations\HasManyThrough;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentThroughTest.php.
 *
 * The fixture models are the generated DbtTh* models over in-memory
 * SQLite. Laravel's commentLikes() and commentProfiles() model methods,
 * through($this->comments())->has('likes'), become through() calls with
 * the typed relation labels; the morph-many local relation's type
 * constraint narrows the intermediate comments.
 *
 * Hack-forced differences: the Post's $withCount is left out, as it does
 * not affect either test, and the boolean column stores 1.
 */
final class EloquentThroughTest extends TestCase {
    public async function test(): Awaitable<void> {
        $db = await self::seed();
        $post = await Models\DbtThPost::query($db)->firstOrFail();
        self::assertEquals(
            2,
            await $post->through(Models\DbtThPostRelations::comments)
                ->has(Models\DbtThCommentRelations::likes)
                ->count(),
        );
    }

    public async function testMorphManyLocalRelationshipReturnsHasManyThrough(
    ): Awaitable<void> {
        $db = await self::seed();
        $post = await Models\DbtThPost::query($db)->firstOrFail();
        await $post->createComments(shape());

        foreach (await $post->comments()->get() as $comment) {
            await $comment->profile()->create(shape());
        }

        $profiles = $post->through(Models\DbtThPostRelations::comments)
            ->has(Models\DbtThCommentRelations::profile);
        self::assertInstanceOf(HasManyThrough::class, $profiles);
        self::assertCount(2, await $profiles->get());
    }

    private static function latestComment(
        Connection $db,
    ): Awaitable<Models\DbtThComment> {
        return Models\DbtThComment::query($db)
            ->orderBy(#id, \Hacklar\Direction::DESC)
            ->firstOrFail();
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        foreach (
            vec[
                Sql::raw(
                    'CREATE TABLE dbt_th_posts (id INTEGER PRIMARY KEY AUTOINCREMENT, public BOOLEAN NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_th_other_commentables (id INTEGER PRIMARY KEY AUTOINCREMENT)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_th_comments (id INTEGER PRIMARY KEY AUTOINCREMENT, commentable_type VARCHAR(255) NOT NULL, commentable_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_th_likes (id INTEGER PRIMARY KEY AUTOINCREMENT, comment_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_th_profiles (id INTEGER PRIMARY KEY AUTOINCREMENT, comment_id INTEGER NOT NULL)',
                ),
            ] as $ddl
        ) {
            await $db->execute($ddl);
        }

        $post = await Models\DbtThPost::create(shape('public' => 1), $db);
        await $post->createComments(shape());
        $comment = await self::latestComment($db);
        await $comment->likes()->create(shape());
        await $comment->likes()->create(shape());

        $other = await Models\DbtThOtherCommentable::create(shape(), $db);
        await $other->createComments(shape());
        $comment2 = await self::latestComment($db);
        await $comment2->likes()->create(shape());
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_through_test(
): Awaitable<void> {
    await (new EloquentThroughTest())->run();
}
