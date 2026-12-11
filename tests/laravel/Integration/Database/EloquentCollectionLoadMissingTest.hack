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
                ->with(#comments, #user)
                ->get(),
        );

        $db->enableQueryLog();

        await $posts->loadMissingEager(
            Models\DbtClmPost::relation(#comments)->with(
                Models\DbtClmComment::relation(#parent)->with(
                    Models\DbtClmComment::relation(#revisions)->constrain(
                        $query ==> $query->select(#comment_id),
                    ),
                ),
            ),
            Models\DbtClmPost::relation(#user)->constrain(
                $query ==> $query->select(#id),
            ),
        );

        self::assertCount(2, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue($comments[0]->relationLoaded(#parent));
        $parent = self::parent($comments[1]);
        self::assertTrue($parent->relationLoaded(#revisions));
        self::assertArrayNotHasKey(
            'id',
            $parent->getRelation(#revisions)[0]
                ->getAttributes(),
        );
    }

    public async function testLoadMissingWithClosure(): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissingEager(
            Models\DbtClmPost::relation(#comments)->with(
                Models\DbtClmComment::relation(#parent)->constrain(
                    $query ==> $query->select(#id),
                ),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue($comments[0]->relationLoaded(#parent));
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

        await $posts->loadMissingEager(
            Models\DbtClmPost::relation(#comments)->with(
                Models\DbtClmComment::relation(#parent)->with(
                    Models\DbtClmComment::relation(#parent),
                ),
            ),
        );

        self::assertCount(2, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue($comments[0]->relationLoaded(#parent));
        self::assertTrue(
            self::parent($comments[1])
                ->relationLoaded(#parent),
        );
    }

    public async function testLoadMissingWithoutInitialLoad(): Awaitable<void> {
        $db = await self::seed();
        $user = await Models\DbtClmUser::query($db)->firstOrFail();
        await $user->loadMissingEager(self::postChain());

        self::assertPostChain($user);
    }

    public async function testLoadMissingWithNestedArraySyntax(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = new EloquentCollection(
            await Models\DbtClmPost::query($db)
                ->with(#user)
                ->get(),
        );

        $db->enableQueryLog();

        await $posts->loadMissingEager(
            Models\DbtClmPost::relation(#comments)->with(
                Models\DbtClmComment::relation(#parent),
            ),
            Models\DbtClmPost::relation(#user),
        );

        self::assertCount(2, $db->getQueryLog());
        self::assertTrue(
            self::comments(vec($posts->all())[0])[0]
                ->relationLoaded(#parent),
        );
        self::assertTrue(vec($posts->all())[0]->relationLoaded(#user));
    }

    public async function testLoadMissingWithMultipleDotNotationRelations(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissingEager(
            Models\DbtClmPost::relation(#comments)->with(
                Models\DbtClmComment::relation(#parent),
            ),
            Models\DbtClmPost::relation(#user)->with(
                Models\DbtClmUser::relation(#posts),
            ),
        );

        self::assertCount(3, $db->getQueryLog());
        self::assertTrue(
            self::comments(vec($posts->all())[0])[0]
                ->relationLoaded(#parent),
        );
        self::assertTrue(vec($posts->all())[0]->relationLoaded(#user));
        $user = vec($posts->all())[0]->getRelation(#user);
        self::assertTrue($user?->relationLoaded(#posts) ?? false);
    }

    public async function testLoadMissingWithNestedArrayWithColon(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissingEager(
            Models\DbtClmPost::relation(#comments)->with(
                Models\DbtClmComment::relation(#parent)->constrain(
                    $query ==> $query->select(#id),
                ),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue($comments[0]->relationLoaded(#parent));
        self::assertArrayNotHasKey(
            'post_id',
            self::parent($comments[1])->getAttributes(),
        );
    }

    public async function testLoadMissingWithNestedArray(): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissingEager(
            Models\DbtClmPost::relation(#comments)->with(
                Models\DbtClmComment::relation(#parent),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        self::assertTrue(
            self::comments(vec($posts->all())[0])[0]
                ->relationLoaded(#parent),
        );
    }

    public async function testLoadMissingWithNestedArrayWithClosure(
    ): Awaitable<void> {
        $db = await self::seed();
        $posts = await self::postsWithComments($db);

        $db->enableQueryLog();

        await $posts->loadMissingEager(
            Models\DbtClmPost::relation(#comments)->with(
                Models\DbtClmComment::relation(#parent)->constrain(
                    $query ==> $query->select(#id),
                ),
            ),
        );

        self::assertCount(1, $db->getQueryLog());
        $comments = self::comments(vec($posts->all())[0]);
        self::assertTrue($comments[0]->relationLoaded(#parent));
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
        await $users->loadMissingEager(self::postChain());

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
        await $activities->loadMissingEager(
            Models\DbtClmActivity::relation(#subject)->morphWith(
                $subject ==> $subject is Models\DbtClmActivitySubjectPost
                    ? $subject->model
                    : null,
                Models\DbtClmPost::relation(#images),
            ),
            Models\DbtClmActivity::relation(#subject)->morphWith(
                $subject ==> $subject is Models\DbtClmActivitySubjectVideo
                    ? $subject->model
                    : null,
                Models\DbtClmVideo::relation(#images),
            ),
        );

        $first = vec($activities->all())[0]->getRelation(#subject);
        $second = vec($activities->all())[1]->getRelation(#subject);
        invariant($first is Models\DbtClmActivitySubjectPost, 'post subject');
        invariant(
            $second is Models\DbtClmActivitySubjectVideo,
            'video subject',
        );
        self::assertEquals(
            vec['post image'],
            Vec\map(
                $first->model->getRelation(#images),
                $image ==> $image->name,
            ),
        );
        self::assertEquals(
            vec['video image'],
            Vec\map(
                $second->model
                    ->getRelation(#images),
                $image ==> $image->name,
            ),
        );
    }

    public async function testLoadMissingWithMultipleNestedArraysCombinedWithDotNotation(
    ): Awaitable<void> {
        $db = await self::seed();
        $users =
            new EloquentCollection(await Models\DbtClmUser::query($db)->get());
        await $users->loadMissingEager(self::postChain());

        self::assertPostChain(vec($users->all())[0]);
    }

    // posts.postRelation.postSubRelations.postSubSubRelations.
    private static function postChain(): \Hacklar\EagerLoad<Models\DbtClmUser> {
        return Models\DbtClmUser::relation(#posts)->with(
            Models\DbtClmPost::relation(#postRelation)->with(
                Models\DbtClmPostRelation::relation(#postSubRelations)->with(
                    Models\DbtClmPostSubRelation::relation(
                        #postSubSubRelations,
                    ),
                ),
            ),
        );
    }

    private static function assertPostChain(Models\DbtClmUser $user): void {
        $posts = $user->getRelation(#posts);
        self::assertCount(2, $posts);
        self::assertNull($posts[0]->getRelation(#postRelation));
        $relation = $posts[1]->getRelation(#postRelation);
        self::assertInstanceOf(Models\DbtClmPostRelation::class, $relation);
        invariant($relation is nonnull, 'post relation');
        $subs = $relation->getRelation(#postSubRelations);
        self::assertCount(1, $subs);
        self::assertInstanceOf(Models\DbtClmPostSubRelation::class, $subs[0]);
        $subSubs = $subs[0]->getRelation(#postSubSubRelations);
        self::assertCount(1, $subSubs);
        self::assertInstanceOf(
            Models\DbtClmPostSubSubRelation::class,
            $subSubs[0],
        );
    }

    private static function comments(
        Models\DbtClmPost $post,
    ): vec<Models\DbtClmComment> {
        return $post->getRelation(#comments);
    }

    private static function parent(
        Models\DbtClmComment $comment,
    ): Models\DbtClmComment {
        $parent = $comment->getRelation(#parent);
        invariant($parent is nonnull, 'The comment has a parent');
        return $parent;
    }

    private static async function postsWithComments(
        Connection $db,
    ): Awaitable<EloquentCollection<Models\DbtClmPost>> {
        return new EloquentCollection(
            await Models\DbtClmPost::query($db)
                ->with(#comments)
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
