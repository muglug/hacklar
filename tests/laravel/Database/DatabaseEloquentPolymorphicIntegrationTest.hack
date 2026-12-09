namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Collection;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentPolymorphicIntegrationTest.php.
 *
 * The users, posts, comments and likes are the fixtures DbtPiUser,
 * DbtPiPost, DbtPiComment and DbtPiLike over an in-memory SQLite database;
 * the morph types are the aliases 'post' and 'comment'.
 *
 * Hack-forced differences:
 * - with('likeable.owner') is the likeable label's per-alias constraint
 *   that eager loads each target's owner.
 * - loadMorph() and loadMorphCount() take one target type per call, so
 *   the comment and post maps are two calls.
 * - The relation's firstOrNew(), firstOrCreate(), createOrFirst() and
 *   updateOrCreate() take the comment's typed insert shape, which names
 *   every required column, so the attributes carry the morph keys; the
 *   relation's query still scopes the lookup to the post's morph type
 *   and key. The lookup matches user_id too, so the other-type row of
 *   testFirstOrCreateIgnoresRowsOfAnotherMorphType has the same user_id
 *   and differs only in its morph type.
 *
 * Left out:
 * - testItLoadsRelationshipsAutomatically,
 *   testItLoadsChainedRelationshipsAutomatically,
 *   testItLoadsNestedRelationshipsAutomatically: generated models have no
 *   default $with eager loads.
 */
final class DatabaseEloquentPolymorphicIntegrationTest extends TestCase {
    public async function testItLoadsNestedRelationshipsOnDemand(
    ): Awaitable<void> {
        $db = await self::seed();
        $like = await Models\DbtPiLike::query($db)
            ->with(self::likeableWithOwner())
            ->firstOrFail();

        self::assertTrue(
            $like->relationLoaded(Models\DbtPiLikeRelations::likeable),
        );
        $comment = self::comment(
            $like->getRelation(Models\DbtPiLikeRelations::likeable),
        );
        self::assertTrue(
            $comment?->relationLoaded(Models\DbtPiCommentRelations::owner) ??
                false,
        );
        self::assertSame(
            (await Models\DbtPiUser::query($db)->firstOrFail())->id,
            $comment?->getRelation(Models\DbtPiCommentRelations::owner)?->id,
        );
    }

    public async function testItLoadsNestedMorphRelationshipsOnDemand(
    ): Awaitable<void> {
        $db = await self::seed();
        $post = await Models\DbtPiPost::query($db)->firstOrFail();
        await $post->likesRelation()->create(shape());

        $models = await Models\DbtPiLike::query($db)
            ->with(self::likeableWithOwner())
            ->orderBy(#id)
            ->get();
        $likes = new Collection($models);
        await $likes->loadMorph(
            Models\DbtPiLikeRelations::likeable,
            self::comment<>,
            Models\DbtPiCommentRelations::commentable,
        );
        await $likes->loadMorph(
            Models\DbtPiLikeRelations::likeable,
            self::post<>,
            Models\DbtPiPostRelations::comments,
        );

        $comment = self::comment(
            $models[0]->getRelation(Models\DbtPiLikeRelations::likeable),
        );
        self::assertTrue(
            $comment?->relationLoaded(Models\DbtPiCommentRelations::owner) ??
                false,
        );
        self::assertTrue(
            $comment?->relationLoaded(
                Models\DbtPiCommentRelations::commentable,
            ) ??
                false,
        );
        $post = self::post(
            $models[1]->getRelation(Models\DbtPiLikeRelations::likeable),
        );
        self::assertTrue(
            $post?->relationLoaded(Models\DbtPiPostRelations::owner) ?? false,
        );
        self::assertTrue(
            $post?->relationLoaded(Models\DbtPiPostRelations::comments) ??
                false,
        );
    }

    public async function testItLoadsNestedMorphRelationshipCountsOnDemand(
    ): Awaitable<void> {
        $db = await self::seed();
        await (await Models\DbtPiPost::query($db)->firstOrFail())
            ->likesRelation()
            ->create(shape());
        await (await Models\DbtPiComment::query($db)->firstOrFail())
            ->likesRelation()
            ->create(shape());

        $models = await Models\DbtPiLike::query($db)
            ->with(self::likeableWithOwner())
            ->orderBy(#id)
            ->get();
        $likes = new Collection($models);
        await $likes->loadMorphCount(
            Models\DbtPiLikeRelations::likeable,
            self::comment<>,
            Models\DbtPiCommentRelations::likes,
        );
        await $likes->loadMorphCount(
            Models\DbtPiLikeRelations::likeable,
            self::post<>,
            Models\DbtPiPostRelations::comments,
        );

        $first = self::comment(
            $models[0]->getRelation(Models\DbtPiLikeRelations::likeable),
        );
        self::assertTrue(
            $first?->relationLoaded(Models\DbtPiCommentRelations::owner) ??
                false,
        );
        self::assertSame(
            2,
            $first?->getAggregate(Models\DbtPiCommentRelations::likes->count()),
        );
        $second = self::post(
            $models[1]->getRelation(Models\DbtPiLikeRelations::likeable),
        );
        self::assertTrue(
            $second?->relationLoaded(Models\DbtPiPostRelations::owner) ?? false,
        );
        self::assertSame(
            1,
            $second?->getAggregate(
                Models\DbtPiPostRelations::comments->count(),
            ),
        );
        $third = self::comment(
            $models[2]->getRelation(Models\DbtPiLikeRelations::likeable),
        );
        self::assertTrue(
            $third?->relationLoaded(Models\DbtPiCommentRelations::owner) ??
                false,
        );
        self::assertSame(
            2,
            $third?->getAggregate(Models\DbtPiCommentRelations::likes->count()),
        );
    }

    public async function testFindOrNewReturnsNewMorphModelWithMorphKeysSet(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await self::createPost($db);
        $comment = await $post->commentsRelation()->findOrNew(999);

        self::assertFalse($comment->exists);
        self::assertSame($post->id, $comment->commentable_id);
        self::assertSame('post', $comment->commentable_type);
    }

    public async function testFindOrNewReturnsExistingMorphModel(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await self::createPost($db);
        $existing = await $post->commentsRelation()
            ->create(shape('body' => 'foo', 'user_id' => 1));
        $comment = await $post->commentsRelation()->findOrNew($existing->id);

        self::assertTrue($comment->exists);
        self::assertSame($existing->id, $comment->id);
    }

    public async function testFirstOrNewReturnsNewMorphModelWithMorphKeysSet(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await self::createPost($db);
        $comment = await $post->commentsRelation()
            ->firstOrNew(self::attributes($post), shape('user_id' => 1));

        self::assertFalse($comment->exists);
        self::assertSame('foo', $comment->body);
        self::assertSame(1, $comment->user_id);
        self::assertSame($post->id, $comment->commentable_id);
        self::assertSame('post', $comment->commentable_type);
        self::assertSame(0, await Models\DbtPiComment::query($db)->count());
    }

    public async function testFirstOrCreateCreatesMorphModelWithMorphKeysSet(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await self::createPost($db);
        $comment = await $post->commentsRelation()
            ->firstOrCreate(self::attributes($post), shape('user_id' => 1));

        self::assertTrue($comment->wasRecentlyCreated);
        await self::assertMorphRow($db, $post);

        $found = await $post->commentsRelation()
            ->firstOrCreate(self::attributes($post), shape('user_id' => 2));
        self::assertFalse($found->wasRecentlyCreated);
        self::assertSame(1, await Models\DbtPiComment::query($db)->count());
    }

    public async function testFirstOrCreateIgnoresRowsOfAnotherMorphType(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await self::createPost($db);
        await Models\DbtPiComment::insert(
            shape(
                'commentable_id' => $post->id,
                'commentable_type' => 'other',
                'body' => 'foo',
                'user_id' => 1,
            ),
            $db,
        );

        $comment = await $post->commentsRelation()
            ->firstOrCreate(self::attributes($post), shape('user_id' => 1));

        self::assertTrue($comment->wasRecentlyCreated);
        self::assertSame('post', $comment->commentable_type);
        self::assertSame(2, await Models\DbtPiComment::query($db)->count());
    }

    public async function testCreateOrFirstCreatesMorphModelWithMorphKeysSet(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await self::createPost($db);
        $comment = await $post->commentsRelation()
            ->createOrFirst(self::attributes($post));

        self::assertTrue($comment->wasRecentlyCreated);
        await self::assertMorphRow($db, $post);
    }

    public async function testUpdateOrCreateCreatesMorphModelWithMorphKeysSet(
    ): Awaitable<void> {
        $db = await integration_database();
        $post = await self::createPost($db);
        $comment = await $post->commentsRelation()
            ->updateOrCreate(self::attributes($post), shape('user_id' => 1));

        self::assertTrue($comment->wasRecentlyCreated);
        await self::assertMorphRow($db, $post);

        $updated = await $post->commentsRelation()
            ->updateOrCreate(self::attributes($post), shape('user_id' => 2));
        self::assertFalse($updated->wasRecentlyCreated);
        self::assertSame(1, await Models\DbtPiComment::query($db)->count());
        self::assertSame(
            2,
            (await Models\DbtPiComment::query($db)->firstOrFail())->user_id,
        );
    }

    private static function attributes(
        Models\DbtPiPost $post,
    ): Models\DbtPiCommentInsert {
        // Laravel's ['body' => 'foo'] plus the columns the insert shape
        // requires, which the lookup then matches too.
        return shape(
            'commentable_id' => $post->id,
            'commentable_type' => 'post',
            'body' => 'foo',
            'user_id' => 1,
        );
    }

    private static function likeableWithOwner(
    ): \Hacklar\EagerLoad<Models\DbtPiLike> {
        return Models\DbtPiLikeRelations::likeable->constrain(shape(
            'post' => (Models\DbtPiPostQuery $q) ==>
                $q->with(Models\DbtPiPostRelations::owner),
            'comment' => (Models\DbtPiCommentQuery $q) ==>
                $q->with(Models\DbtPiCommentRelations::owner),
        ));
    }

    public static function comment(
        ?Models\DbtPiLikeLikeable $target,
    ): ?Models\DbtPiComment {
        return
            $target is Models\DbtPiLikeLikeableComment ? $target->model : null;
    }

    public static function post(
        ?Models\DbtPiLikeLikeable $target,
    ): ?Models\DbtPiPost {
        return $target is Models\DbtPiLikeLikeablePost ? $target->model : null;
    }

    private static async function assertMorphRow(
        Connection $db,
        Models\DbtPiPost $post,
    ): Awaitable<void> {
        self::assertSame(1, await Models\DbtPiComment::query($db)->count());
        $row = await Models\DbtPiComment::query($db)->firstOrFail();
        self::assertSame($post->id, $row->commentable_id);
        self::assertSame('post', $row->commentable_type);
        self::assertSame('foo', $row->body);
        self::assertSame(1, $row->user_id);
    }

    private static function createPost(
        Connection $db,
    ): Awaitable<Models\DbtPiPost> {
        return Models\DbtPiPost::create(
            shape('user_id' => 1, 'title' => 'Title', 'body' => 'Body'),
            $db,
        );
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await integration_database();
        $taylor = await Models\DbtPiUser::create(
            shape('id' => 1, 'email' => 'taylorotwell@gmail.com'),
            $db,
        );
        $post = await $taylor->posts()
            ->create(shape('title' => 'A title', 'body' => 'A body'));
        $comment = await $post->commentsRelation()
            ->create(shape('body' => 'A comment body', 'user_id' => 1));
        await $comment->likesRelation()->create(shape());
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_polymorphic_integration_test(
): Awaitable<void> {
    await (new DatabaseEloquentPolymorphicIntegrationTest())->run();
}
