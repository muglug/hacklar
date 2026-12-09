namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Collection as EloquentCollection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentCollectionLoadMissingTest.php.
 *
 * The fixture models are the generated DbtClm* models over in-memory
 * SQLite. Laravel's relation strings become typed labels:
 * 'comments.parent' is comments->with(parent), the nested array syntax
 * ['comments' => ['parent']] is the same nesting, and the column lists
 * ('user:id', 'revisions:revisions.comment_id') and closures are
 * constrain() callbacks that select the columns.
 *
 * Hack-forced difference: 'subject.images' on a morphTo of two types is a
 * morphWith() per target type, since a nested relation is typed by its
 * parent model.
 */
final class EloquentCollectionLoadMissingTest extends TestCase {
    public async function testLoadMissing(): Awaitable<void> {
        $db = await self::seed();
        $posts = new EloquentCollection(
            await Models\DbtClmPost::query($db)
                ->with(
                    Models\DbtClmPostRelations::comments,
                    Models\DbtClmPostRelations::user,
                )
                ->get(),
        );

        $db->enableQueryLog();

        await $posts->loadMissing(
            Models\DbtClmPostRelations::comments->with(
                Models\DbtClmCommentRelations::parent->with(
                    Models\DbtClmCommentRelations::revisions->constrain(
                        $query ==> $query->select(#comment_id),
                    ),
                ),
            ),
            Models\DbtClmPostRelations::user->constrain(
                $query ==> $query->select(#id),
            ),
        );

        self::assertCount(2, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue(
            $comments[0]->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
        $parent = self::parent($comments[1]);
        self::assertTrue(
            $parent->relationLoaded(Models\DbtClmCommentRelations::revisions),
        );
        self::assertArrayNotHasKey(
            'id',
            $parent->getRelation(Models\DbtClmCommentRelations::revisions)[0]
                ->getAttributes(),
        );
    }

    public async function testLoadMissingWithClosure(): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissing(
            Models\DbtClmPostRelations::comments->with(
                Models\DbtClmCommentRelations::parent->constrain(
                    $query ==> $query->select(#id),
                ),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue(
            $comments[0]->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
        self::assertArrayNotHasKey(
            'post_id',
            self::parent($comments[1])->getAttributes(),
        );
    }

    public async function testLoadMissingWithDuplicateRelationName(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissing(
            Models\DbtClmPostRelations::comments->with(
                Models\DbtClmCommentRelations::parent->with(
                    Models\DbtClmCommentRelations::parent,
                ),
            ),
        );

        self::assertCount(2, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue(
            $comments[0]->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
        self::assertTrue(
            self::parent($comments[1])
                ->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
    }

    public async function testLoadMissingWithoutInitialLoad(): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\DbtClmUser::query($db)->firstOrFail();
        await $user->loadMissing(self::postChain());

        self::assertPostChain($user);
    }

    public async function testLoadMissingWithNestedArraySyntax(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = new EloquentCollection(
            await Models\DbtClmPost::query($db)
                ->with(Models\DbtClmPostRelations::user)
                ->get(),
        );

        $db->enableQueryLog();

        await $posts->loadMissing(
            Models\DbtClmPostRelations::comments->with(
                Models\DbtClmCommentRelations::parent,
            ),
            Models\DbtClmPostRelations::user,
        );

        self::assertCount(2, $db->getQueryLog());
        self::assertTrue(
            self::comments(vec($posts->all())[0])[0]
                ->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
        self::assertTrue(
            vec($posts->all())[0]->relationLoaded(
                Models\DbtClmPostRelations::user,
            ),
        );
    }

    public async function testLoadMissingWithMultipleDotNotationRelations(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissing(
            Models\DbtClmPostRelations::comments->with(
                Models\DbtClmCommentRelations::parent,
            ),
            Models\DbtClmPostRelations::user->with(
                Models\DbtClmUserRelations::posts,
            ),
        );

        self::assertCount(3, $db->getQueryLog());
        self::assertTrue(
            self::comments(vec($posts->all())[0])[0]
                ->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
        self::assertTrue(
            vec($posts->all())[0]->relationLoaded(
                Models\DbtClmPostRelations::user,
            ),
        );
        $user = vec($posts->all())[0]->getRelation(
            Models\DbtClmPostRelations::user,
        );
        self::assertTrue(
            $user?->relationLoaded(Models\DbtClmUserRelations::posts) ?? false,
        );
    }

    public async function testLoadMissingWithNestedArrayWithColon(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissing(
            Models\DbtClmPostRelations::comments->with(
                Models\DbtClmCommentRelations::parent->constrain(
                    $query ==> $query->select(#id),
                ),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue(
            $comments[0]->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
        self::assertArrayNotHasKey(
            'post_id',
            self::parent($comments[1])->getAttributes(),
        );
    }

    public async function testLoadMissingWithNestedArray(): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissing(
            Models\DbtClmPostRelations::comments->with(
                Models\DbtClmCommentRelations::parent,
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertTrue(
            self::comments(vec($posts->all())[0])[0]
                ->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
    }

    public async function testLoadMissingWithNestedArrayWithClosure(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissing(
            Models\DbtClmPostRelations::comments->with(
                Models\DbtClmCommentRelations::parent->constrain(
                    $query ==> $query->select(#id),
                ),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue(
            $comments[0]->relationLoaded(Models\DbtClmCommentRelations::parent),
        );
        self::assertArrayNotHasKey(
            'post_id',
            self::parent($comments[1])->getAttributes(),
        );
    }

    public async function testLoadMissingWithMultipleNestedArrays(
    ): Awaitable<void> {
        $db = await self::seed();
        $users =
            new EloquentCollection(await Models\DbtClmUser::query($db)->get());
        await $users->loadMissing(self::postChain());

        self::assertPostChain(vec($users->all())[0]);
    }

    public async function testLoadMissingWithNestedRelationOnMorphToOfDifferentTypes(
    ): Awaitable<void> {
        $db = await self::seed();
        $post = await Models\DbtClmPost::query($db)->findOrFail(1);
        $video = await Models\DbtClmVideo::create(shape(), $db);
        await $post->createImages(shape('name' => 'post image'));
        await $video->createImages(shape('name' => 'video image'));
        await Models\DbtClmActivity::insert(
            Models\DbtClmActivity::withSubject(
                shape(),
                new Models\DbtClmActivitySubjectPost($post),
            ),
            $db,
        );
        await Models\DbtClmActivity::insert(
            Models\DbtClmActivity::withSubject(
                shape(),
                new Models\DbtClmActivitySubjectVideo($video),
            ),
            $db,
        );

        $activities = new EloquentCollection(
            await Models\DbtClmActivity::query($db)->get(),
        );
        await $activities->loadMissing(
            Models\DbtClmActivityRelations::subject->morphWith(
                $subject ==> $subject is Models\DbtClmActivitySubjectPost
                    ? $subject->model
                    : null,
                Models\DbtClmPostRelations::images,
            ),
            Models\DbtClmActivityRelations::subject->morphWith(
                $subject ==> $subject is Models\DbtClmActivitySubjectVideo
                    ? $subject->model
                    : null,
                Models\DbtClmVideoRelations::images,
            ),
        );

        $first = vec($activities->all())[0]->getRelation(
            Models\DbtClmActivityRelations::subject,
        );
        $second = vec($activities->all())[1]->getRelation(
            Models\DbtClmActivityRelations::subject,
        );
        invariant($first is Models\DbtClmActivitySubjectPost, 'post subject');
        invariant(
            $second is Models\DbtClmActivitySubjectVideo,
            'video subject',
        );
        self::assertEquals(
            vec['post image'],
            Vec\map(
                $first->model->getRelation(Models\DbtClmPostRelations::images),
                $image ==> $image->name,
            ),
        );
        self::assertEquals(
            vec['video image'],
            Vec\map(
                $second->model
                    ->getRelation(Models\DbtClmVideoRelations::images),
                $image ==> $image->name,
            ),
        );
    }

    public async function testLoadMissingWithMultipleNestedArraysCombinedWithDotNotation(
    ): Awaitable<void> {
        $db = await self::seed();
        $users =
            new EloquentCollection(await Models\DbtClmUser::query($db)->get());
        await $users->loadMissing(self::postChain());

        self::assertPostChain(vec($users->all())[0]);
    }

    // posts.postRelation.postSubRelations.postSubSubRelations.
    private static function postChain(): \Hacklar\EagerLoad<Models\DbtClmUser> {
        return Models\DbtClmUserRelations::posts->with(
            Models\DbtClmPostRelations::postRelation->with(
                Models\DbtClmPostRelationRelations::postSubRelations->with(
                    Models\DbtClmPostSubRelationRelations::postSubSubRelations,
                ),
            ),
        );
    }

    private static function assertPostChain(Models\DbtClmUser $user): void {
        $posts = $user->getRelation(Models\DbtClmUserRelations::posts);
        self::assertCount(2, $posts);
        self::assertNull(
            $posts[0]->getRelation(Models\DbtClmPostRelations::postRelation),
        );
        $relation =
            $posts[1]->getRelation(Models\DbtClmPostRelations::postRelation);
        self::assertInstanceOf(Models\DbtClmPostRelation::class, $relation);
        invariant($relation is nonnull, 'post relation');
        $subs = $relation->getRelation(
            Models\DbtClmPostRelationRelations::postSubRelations,
        );
        self::assertCount(1, $subs);
        self::assertInstanceOf(Models\DbtClmPostSubRelation::class, $subs[0]);
        $subSubs = $subs[0]->getRelation(
            Models\DbtClmPostSubRelationRelations::postSubSubRelations,
        );
        self::assertCount(1, $subSubs);
        self::assertInstanceOf(
            Models\DbtClmPostSubSubRelation::class,
            $subSubs[0],
        );
    }

    private static function comments(
        Models\DbtClmPost $post,
    ): vec<Models\DbtClmComment> {
        return $post->getRelation(Models\DbtClmPostRelations::comments);
    }

    private static function parent(
        Models\DbtClmComment $comment,
    ): Models\DbtClmComment {
        $parent = $comment->getRelation(Models\DbtClmCommentRelations::parent);
        invariant($parent is nonnull, 'The comment has a parent');
        return $parent;
    }

    private static async function postsWithComments(
        Connection $db,
    ): Awaitable<EloquentCollection<Models\DbtClmPost>> {
        return new EloquentCollection(
            await Models\DbtClmPost::query($db)
                ->with(Models\DbtClmPostRelations::comments)
                ->get(),
        );
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        foreach (
            vec[
                Sql::raw(
                    'CREATE TABLE dbt_clm_users (id INTEGER PRIMARY KEY AUTOINCREMENT)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_posts (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_comments (id INTEGER PRIMARY KEY AUTOINCREMENT, parent_id INTEGER NULL, post_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_revisions (id INTEGER PRIMARY KEY AUTOINCREMENT, comment_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_post_relations (id INTEGER PRIMARY KEY AUTOINCREMENT, post_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_post_sub_relations (id INTEGER PRIMARY KEY AUTOINCREMENT, post_relation_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_post_sub_sub_relations (id INTEGER PRIMARY KEY AUTOINCREMENT, post_sub_relation_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_videos (id INTEGER PRIMARY KEY AUTOINCREMENT)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_images (id INTEGER PRIMARY KEY AUTOINCREMENT, imageable_type VARCHAR(255) NOT NULL, imageable_id INTEGER NOT NULL, name VARCHAR(255) NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_clm_activities (id INTEGER PRIMARY KEY AUTOINCREMENT, subject_type VARCHAR(255) NOT NULL, subject_id INTEGER NOT NULL)',
                ),
            ] as $ddl
        ) {
            await $db->execute($ddl);
        }
        await Models\DbtClmUser::create(shape(), $db);
        await Models\DbtClmPost::query($db)->insert(vec[
            shape('user_id' => 1),
            shape('user_id' => 1),
        ]);
        await Models\DbtClmComment::query($db)->insert(vec[
            shape('parent_id' => null, 'post_id' => 1),
            shape('parent_id' => 1, 'post_id' => 1),
            shape('parent_id' => 2, 'post_id' => 1),
        ]);
        await Models\DbtClmRevision::create(shape('comment_id' => 1), $db);
        await Models\DbtClmPostRelation::create(shape('post_id' => 2), $db);
        await Models\DbtClmPostSubRelation::create(
            shape('post_relation_id' => 1),
            $db,
        );
        await Models\DbtClmPostSubSubRelation::create(
            shape('post_sub_relation_id' => 1),
            $db,
        );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_collection_load_missing_test(
): Awaitable<void> {
    await (new EloquentCollectionLoadMissingTest())->run();
}
