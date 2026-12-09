namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Eloquent\Collection;

/**
 * Port of laravel/framework
 * tests/Integration/Database/EloquentMorphToLazyEagerLoadingTest.php.
 *
 * The users, posts, videos and comments are the fixtures DbtMoUser,
 * DbtMoPost, DbtMoVideo and DbtMoComment over an in-memory SQLite
 * database.
 *
 * Hack-forced difference: Post's $with = ['user'] would apply to every
 * DbtMoPost query, and the generated morph loader queries DbtMoPost
 * itself, so the user is eager loaded through the morphTo label's
 * per-alias constraint. The three queries are the same: posts, their
 * users, and videos.
 */
final class EloquentMorphToLazyEagerLoadingTest extends TestCase {
    public async function testLazyEagerLoading(): Awaitable<void> {
        $db = await morph_comments_database();
        $models = await Models\DbtMoComment::query($db)->orderBy(#id)->get();
        $comments = new Collection($models);

        $db->enableQueryLog();
        await $comments->load(
            Models\DbtMoCommentRelations::commentable->constrain(shape(
                'post' => (Models\DbtMoPostQuery $query) ==>
                    $query->with(Models\DbtMoPostRelations::user),
            )),
        );

        self::assertCount(3, $db->getQueryLog());
        self::assertTrue(
            $models[0]->relationLoaded(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
        self::assertTrue(
            morph_post(
                $models[0]->getRelation(
                    Models\DbtMoCommentRelations::commentable,
                ),
            )?->relationLoaded(Models\DbtMoPostRelations::user) ??
                false,
        );
        self::assertTrue(
            $models[1]->relationLoaded(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_to_lazy_eager_loading_test(
): Awaitable<void> {
    await (new EloquentMorphToLazyEagerLoadingTest())->run();
}
