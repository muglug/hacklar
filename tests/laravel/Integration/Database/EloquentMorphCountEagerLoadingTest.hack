namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework
 * tests/Integration/Database/EloquentMorphCountEagerLoadingTest.php.
 *
 * The likes, views, posts, videos and comments are the fixtures
 * DbtMoLike, DbtMoView, DbtMoPost, DbtMoVideo and DbtMoComment over an
 * in-memory SQLite database. morphWithCount([Post::class => ['likes']])
 * is the morphTo label's morphWithCount() with the post alias's count
 * projections.
 *
 * Left out: the views_count null check on the video. A count that was not
 * projected has no typed value, so getAggregate() fails instead of
 * returning null.
 */
final class EloquentMorphCountEagerLoadingTest extends TestCase {
    public async function testWithMorphCountLoading(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoComment::query($db)
            ->with(
                Models\DbtMoCommentRelations::commentable->morphWithCount(shape(
                    'post' => vec[Models\DbtMoPostRelations::likes->count()],
                )),
            )
            ->orderBy(#id)
            ->get();

        self::assertTrue(
            $comments[0]->relationLoaded(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
        self::assertSame(
            2,
            morph_post(
                $comments[0]->getRelation(
                    Models\DbtMoCommentRelations::commentable,
                ),
            )?->getAggregate(Models\DbtMoPostRelations::likes->count()),
        );
        self::assertTrue(
            $comments[1]->relationLoaded(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
        self::assertNotNull(morph_video(
            $comments[1]->getRelation(
                Models\DbtMoCommentRelations::commentable,
            ),
        ));
    }

    public async function testWithMorphCountLoadingWithSingleRelation(
    ): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoComment::query($db)
            ->with(
                Models\DbtMoCommentRelations::commentable->morphWithCount(shape(
                    'post' => vec[Models\DbtMoPostRelations::likes->count()],
                )),
            )
            ->orderBy(#id)
            ->get();

        self::assertTrue(
            $comments[0]->relationLoaded(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
        self::assertSame(
            2,
            morph_post(
                $comments[0]->getRelation(
                    Models\DbtMoCommentRelations::commentable,
                ),
            )?->getAggregate(Models\DbtMoPostRelations::likes->count()),
        );
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $post = await Models\DbtMoPost::create(shape(), $db);
        $video = await Models\DbtMoVideo::create(shape(), $db);
        await (new Models\DbtMoLike($db))->post()->associate($post)->save();
        await (new Models\DbtMoLike($db))->post()->associate($post)->save();
        await (new Models\DbtMoView($db))->video()->associate($video)->save();
        await (new Models\DbtMoComment($db))->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentablePost($post))
            ->save();
        await (new Models\DbtMoComment($db))->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentableVideo($video))
            ->save();
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_count_eager_loading_test(
): Awaitable<void> {
    await (new EloquentMorphCountEagerLoadingTest())->run();
}
