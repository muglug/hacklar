namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Relations\MorphOne;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphManyTest.php.
 *
 * The post and comment are the fixtures DbtMoPost and DbtMoComment over an
 * in-memory SQLite database. A comment's replies are its own morphMany
 * with the 'comment' alias.
 *
 * Hack-forced differences:
 * - Post's $withCount is applied on the query with withCount().
 * - There is no Carbon::setTestNow(), so testCanMorphOne stores each
 *   comment's created_at itself; latestComment() and oldestComment() are
 *   built from comments()->one() in the test, as the model methods do.
 */
final class EloquentMorphManyTest extends TestCase {
    public async function testUpdateModelWithDefaultWithCount(
    ): Awaitable<void> {
        $db = await integration_database();
        $created =
            await Models\DbtMoPost::create($db, shape('title' => 'Random'));
        $post = await Models\DbtMoPost::query($db)
            ->withCount(Models\DbtMoPostRelations::comments)
            ->findOrFail($created->id);
        await $post->update(shape('title' => 'new name'));

        self::assertSame('new name', $post->title);
        self::assertSame(
            0,
            $post->getAggregate(Models\DbtMoPostRelations::comments->count()),
        );
    }

    public async function test_self_referencing_existence_query(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await Models\DbtMoPost::create($db, shape('title' => 'foo'));
        $comment = (new Models\DbtMoComment($db, shape('name' => 'foo')))
            ->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentablePost($post));
        await $comment->save();
        $reply = (new Models\DbtMoComment($db, shape('name' => 'bar')))
            ->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentableComment($comment));
        await $reply->save();

        $comments = await Models\DbtMoComment::query($db)
            ->has(Models\DbtMoCommentRelations::replies)
            ->get();

        self::assertSame(vec[1], \HH\Lib\Vec\map($comments, $c ==> $c->id));
    }

    public async function testCanMorphOne(): Awaitable<void> {
        $db = await integration_database();
        $post = await Models\DbtMoPost::create(
            $db,
            shape('title' => 'Your favorite book by C.S. Lewis'),
        );
        $oldestComment = await self::comment(
            $post,
            'The Allegory Of Love',
            '1990-02-02 12:00:00',
        );
        await self::comment(
            $post,
            'The Screwtape Letters',
            '2000-07-02 09:00:00',
        );
        $latestComment = await self::comment(
            $post,
            'The Silver Chair',
            '2022-01-01 00:00:00',
        );

        self::assertInstanceOf(
            MorphOne::class,
            $post->commentsRelation()->one(),
        );
        $latest = await $post->commentsRelation()
            ->one()
            ->latestOfMany()
            ->getResults();
        $oldest = await $post->commentsRelation()
            ->one()
            ->oldestOfMany()
            ->getResults();
        self::assertSame($latestComment->id, $latest?->id);
        self::assertSame($oldestComment->id, $oldest?->id);
    }

    private static async function comment(
        Models\DbtMoPost $post,
        string $name,
        string $createdAt,
    ): Awaitable<Models\DbtMoComment> {
        $comment = (
            new Models\DbtMoComment(
                $post->getConnection(),
                shape('name' => $name, 'created_at' => $createdAt),
            )
        )
            ->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentablePost($post));
        await $comment->save();
        return $comment;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_many_test(): Awaitable<void> {
    await (new EloquentMorphManyTest())->run();
}
