namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMorphEagerLoadingTest.php.
 *
 * The users, posts, videos, actions and comments are the fixtures
 * DbtMoUser (soft deleting), DbtMoPost, DbtMoVideo, DbtMoAction and
 * DbtMoComment over an in-memory SQLite database.
 *
 * Hack-forced differences:
 * - morphWith([Post::class => ['user']]) is the morphTo label's
 *   constrain() with a per-alias callback that eager loads the post's
 *   user. The morph map is always the generated aliases, so the class and
 *   alias variants are the same case.
 * - Action's target is morphTo()->withTrashed(): the eager load is
 *   constrained with withTrashed() on the user query, and the lazy load
 *   goes through targetRelation()->withTrashed(). $action->target reads
 *   the loaded relation with getRelation().
 */
final class EloquentMorphEagerLoadingTest extends TestCase {
    public async function testWithMorphLoading(): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoComment::query($db)
            ->with(self::commentableWithUser())
            ->orderBy(#id)
            ->get();

        self::assertCount(2, $comments);
        self::assertTrue(
            $comments[0]->relationLoaded(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
        $post = $comments[0]->getRelation(
            Models\DbtMoCommentRelations::commentable,
        );
        self::assertInstanceOf(
            Models\DbtMoCommentCommentablePost::class,
            $post,
        );
        invariant($post is Models\DbtMoCommentCommentablePost, 'post');
        self::assertTrue(
            $post->model->relationLoaded(Models\DbtMoPostRelations::user),
        );
        self::assertTrue(
            $comments[1]->relationLoaded(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
        self::assertInstanceOf(
            Models\DbtMoCommentCommentableVideo::class,
            $comments[1]->getRelation(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
    }

    public async function testWithMorphLoadingWithSingleRelation(
    ): Awaitable<void> {
        $db = await self::seed();
        $comments = await Models\DbtMoComment::query($db)
            ->with(self::commentableWithUser())
            ->orderBy(#id)
            ->get();

        self::assertTrue(
            $comments[0]->relationLoaded(
                Models\DbtMoCommentRelations::commentable,
            ),
        );
        $post = $comments[0]->getRelation(
            Models\DbtMoCommentRelations::commentable,
        );
        invariant($post is Models\DbtMoCommentCommentablePost, 'post');
        self::assertTrue(
            $post->model->relationLoaded(Models\DbtMoPostRelations::user),
        );
    }

    public async function testMorphLoadingMixedWithTrashedRelations(
    ): Awaitable<void> {
        $db = await self::seed();
        $action = await Models\DbtMoAction::query($db)
            ->with(
                Models\DbtMoActionRelations::target->constrain(shape(
                    'user' => (Models\DbtMoUserQuery $query) ==>
                        $query->withTrashed(),
                )),
            )
            ->orderBy(#id)
            ->get();

        self::assertCount(2, $action);
        self::assertTrue(
            $action[0]->relationLoaded(Models\DbtMoActionRelations::target),
        );
        self::assertInstanceOf(
            Models\DbtMoActionTargetVideo::class,
            $action[0]->getRelation(Models\DbtMoActionRelations::target),
        );
        self::assertTrue(
            $action[1]->relationLoaded(Models\DbtMoActionRelations::target),
        );
        self::assertInstanceOf(
            Models\DbtMoActionTargetUser::class,
            $action[1]->getRelation(Models\DbtMoActionRelations::target),
        );
    }

    public async function testMorphWithTrashedRelationLazyLoading(
    ): Awaitable<void> {
        $db = await self::seed();
        $deletedUser = await Models\DbtMoUser::create(
            $db,
            shape('deleted_at' => '2024-01-01 00:00:00'),
        );
        $action = new Models\DbtMoAction($db);
        await $action->targetRelation()
            ->associate(new Models\DbtMoActionTargetUser($deletedUser))
            ->save();

        // The model is already set by associate, not read from the database.
        self::assertInstanceOf(
            Models\DbtMoActionTargetUser::class,
            $action->getRelation(Models\DbtMoActionRelations::target),
        );
        $action->unsetRelation(Models\DbtMoActionRelations::target);
        self::assertInstanceOf(
            Models\DbtMoActionTargetUser::class,
            await $action->targetRelation()->withTrashed()->getResults(),
        );
    }

    private static function commentableWithUser(
    ): \Hacklar\EagerLoad<Models\DbtMoComment> {
        return Models\DbtMoCommentRelations::commentable->constrain(shape(
            'post' => (Models\DbtMoPostQuery $query) ==>
                $query->with(Models\DbtMoPostRelations::user),
        ));
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $user = await Models\DbtMoUser::create($db, shape());
        $user2 = await Models\DbtMoUser::create(
            $db,
            shape('deleted_at' => '2024-01-01 00:00:00'),
        );
        $post = new Models\DbtMoPost($db);
        await $post->user()->associate($user)->save();
        $video = await Models\DbtMoVideo::create($db, shape());
        await (new Models\DbtMoComment($db))->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentablePost($post))
            ->save();
        await (new Models\DbtMoComment($db))->commentableRelation()
            ->associate(new Models\DbtMoCommentCommentableVideo($video))
            ->save();
        await (new Models\DbtMoAction($db))->targetRelation()
            ->associate(new Models\DbtMoActionTargetVideo($video))
            ->save();
        await (new Models\DbtMoAction($db))->targetRelation()
            ->associate(new Models\DbtMoActionTargetUser($user2))
            ->save();
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_morph_eager_loading_test(
): Awaitable<void> {
    await (new EloquentMorphEagerLoadingTest())->run();
}
