namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphToEagerLoadTest.php.
 *
 * The articles, videos and comments are the fixtures DbtMoArticle
 * (string slug key), DbtMoUuidVideo (string id key) and DbtMoKeyedComment
 * (string commentable_id) over an in-memory SQLite database.
 *
 * Hack-forced differences:
 * - A morphTo's targets share one key type, so the integer-keyed post of
 *   testEagerLoadingResolvesRelationWithPrimitivePrimaryKey is left out:
 *   a string morph key cannot point at it.
 * - Generated keys are typed scalars: the article's slug is the enum's
 *   string value rather than an ArticleSlug cast, and the video's id is
 *   the UUID string rather than a Uuid value object.
 */
final class EloquentMorphToEagerLoadTest extends TestCase {
    public async function testEagerLoadingResolvesRelationWithBackedEnumPrimaryKey(
    ): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoKeyedComment::query($db)
            ->with(Models\DbtMoKeyedCommentRelations::commentable)
            ->where(#commentable_type, 'article')
            ->get();

        $article = $comments[0]->getRelation(
            Models\DbtMoKeyedCommentRelations::commentable,
        );
        self::assertNotNull($article);
        self::assertInstanceOf(
            Models\DbtMoKeyedCommentCommentableArticle::class,
            $article,
        );
        invariant(
            $article is Models\DbtMoKeyedCommentCommentableArticle,
            'article',
        );
        self::assertSame(
            ArticleSlug::Review,
            ArticleSlug::assert($article->model->slug),
        );
    }

    public async function testEagerLoadingResolvesRelationWithUuidValueObjectPrimaryKey(
    ): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoKeyedComment::query($db)
            ->with(Models\DbtMoKeyedCommentRelations::commentable)
            ->where(#commentable_type, 'video')
            ->get();

        $video = $comments[0]->getRelation(
            Models\DbtMoKeyedCommentRelations::commentable,
        );
        self::assertNotNull($video);
        invariant($video is Models\DbtMoKeyedCommentCommentableVideo, 'video');
        self::assertSame(
            '550e8400-e29b-41d4-a716-446655440000',
            $video->model->id,
        );
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $article = await Models\DbtMoArticle::create(
            shape('slug' => ArticleSlug::Review),
            $db,
        );
        $video = await Models\DbtMoUuidVideo::create(
            shape('id' => '550e8400-e29b-41d4-a716-446655440000'),
            $db,
        );
        $comment = new Models\DbtMoKeyedComment($db);
        await $comment->commentableRelation()
            ->associate(
                new Models\DbtMoKeyedCommentCommentableArticle($article),
            )
            ->save();
        $comment = new Models\DbtMoKeyedComment($db);
        $comment->commentable_type = 'video';
        $comment->commentable_id = $video->id;
        await $comment->save();
        return $db;
    }
}

enum ArticleSlug: string as string {
    Review = 'review';
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_to_eager_load_test(
): Awaitable<void> {
    await (new EloquentMorphToEagerLoadTest())->run();
}
