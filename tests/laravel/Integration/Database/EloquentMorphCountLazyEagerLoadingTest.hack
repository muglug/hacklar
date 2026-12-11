namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework
 * tests/Integration/Database/EloquentMorphCountLazyEagerLoadingTest.php.
 *
 * The likes, posts and comments are the fixtures DbtMoLike, DbtMoPost and
 * DbtMoComment over an in-memory SQLite database. loadMorphCount() takes
 * the morphTo label, a target that picks the post from the relation
 * value, and the post's relation labels; likes_count is read with
 * getAggregate().
 */
final class EloquentMorphCountLazyEagerLoadingTest extends TestCase {
    public async function testLazyEagerLoading(): Awaitable<void> {
        $db = await integration_database();
        $post = await Models\DbtMoPost::create(shape(), $db);
        await (new Models\DbtMoLike($db))->post()->associate($post)->save();
        await (new Models\DbtMoLike($db))->post()->associate($post)->save();
        await (new Models\DbtMoComment($db))->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentablePost($post))
            ->save();

        $comment = await Models\DbtMoComment::query($db)->firstOrFail();
        // The target model is explicit: Hakana does not infer it from a
        // method reference before reading the label of its relations.
        await $comment->loadMorphCount<_, _, _, _, Models\DbtMoPost, _>(
            #commentable,
            morph_post<>,
            #likes,
        );

        self::assertTrue($comment->relationLoaded(#commentable));
        self::assertSame(
            2,
            morph_post($comment->getRelation(#commentable))?->getAggregate(
                Models\DbtMoPost::relation(#likes)->count(),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_count_lazy_eager_loading_test(
): Awaitable<void> {
    await (new EloquentMorphCountLazyEagerLoadingTest())->run();
}
