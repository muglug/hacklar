namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentMultiDimensionalArrayEagerLoadingTest.php.
 *
 * The fixture models are the generated DbtMda* models over in-memory
 * SQLite. Laravel's multi-dimensional with() arrays become nested typed
 * labels: ['posts' => ['comments' => ['tags'], 'image']] is
 * posts->with(comments->with(tags), image), a column list such as
 * 'posts:id,title,user_id' is a constrain() that selects the columns, and
 * a closure is a constrain() callback.
 *
 * Hack-forced differences:
 * - comments_count and tags_count are read with getAggregate() from the
 *   count labels.
 * - testItMixesConstraintsFromDotNotation merges Laravel's two posts
 *   entries ('posts.comments' and 'posts:id,title,user_id') into one
 *   nested label, since each label carries its own constraints.
 */
final class EloquentMultiDimensionalArrayEagerLoadingTest extends TestCase {
    public async function testItCanEagerLoad(): Awaitable<void> {
        $db = await self::seed();
        $db->enableQueryLog();
        $users = await Models\DbtMdaUser::query($db)
            ->with(
                Models\DbtMdaUserRelations::avatar,
                Models\DbtMdaUserRelations::posts->with(
                    Models\DbtMdaPostRelations::comments->with(
                        Models\DbtMdaCommentRelations::tags,
                    ),
                    Models\DbtMdaPostRelations::image,
                ),
            )
            ->get();

        self::assertCount(6, $db->getQueryLog());
        self::assertCount(1, $users);
        self::assertTrue(
            $users[0]->relationLoaded(Models\DbtMdaUserRelations::avatar),
        );
        self::assertNotNull(
            $users[0]->getRelation(Models\DbtMdaUserRelations::avatar),
        );
        self::assertTrue(
            $users[0]->relationLoaded(Models\DbtMdaUserRelations::posts),
        );
        $posts = $users[0]->getRelation(Models\DbtMdaUserRelations::posts);
        self::assertCount(2, $posts);
        self::assertTrue($posts[0]->isNot($posts[1]));
        self::assertTrue(C\every(
            $posts,
            $post ==> $post->relationLoaded(Models\DbtMdaPostRelations::image),
        ));
        $images = Vec\map(
            $posts,
            $post ==> $post->getRelation(Models\DbtMdaPostRelations::image),
        );
        self::assertCount(2, $images);
        self::assertTrue($images[0]?->isNot($images[1]) ?? false);
        self::assertTrue(C\every(
            $posts,
            $post ==>
                $post->relationLoaded(Models\DbtMdaPostRelations::comments),
        ));
        $comments = self::comments($posts);
        self::assertCount(2, $comments);
        self::assertTrue($comments[0]->isNot($comments[1]));
        self::assertTrue(C\every(
            $comments,
            $comment ==>
                $comment->relationLoaded(Models\DbtMdaCommentRelations::tags),
        ));
        self::assertCount(6, self::tags($comments));
    }

    public async function testItAppliesConstraintsViaClosuresAndCanContinueEagerLoading(
    ): Awaitable<void> {
        $db = await self::seed();
        $db->enableQueryLog();
        $users = await Models\DbtMdaUser::query($db)
            ->with(
                Models\DbtMdaUserRelations::posts->constrain(
                    $query ==> $query
                        ->withCount(Models\DbtMdaPostRelations::comments)
                        ->with(
                            Models\DbtMdaPostRelations::comments->with(
                                Models\DbtMdaCommentRelations::tags,
                            ),
                        ),
                ),
            )
            ->get();

        self::assertCount(4, $db->getQueryLog());
        self::assertCount(1, $users);
        self::assertTrue(
            $users[0]->relationLoaded(Models\DbtMdaUserRelations::posts),
        );
        $posts = $users[0]->getRelation(Models\DbtMdaUserRelations::posts);
        self::assertCount(2, $posts);
        foreach ($posts as $post) {
            self::assertEquals(
                1,
                $post->getAggregate(
                    Models\DbtMdaPostRelations::comments->count(),
                ),
            );
        }
        self::assertTrue(C\every(
            $posts,
            $post ==>
                $post->relationLoaded(Models\DbtMdaPostRelations::comments),
        ));
        $comments = self::comments($posts);
        self::assertCount(2, $comments);
        self::assertTrue(C\every(
            $comments,
            $comment ==>
                $comment->relationLoaded(Models\DbtMdaCommentRelations::tags),
        ));
    }

    public async function testItCanSpecifyAttributesToSelectInKeys(
    ): Awaitable<void> {
        $db = await self::seed();
        $db->enableQueryLog();
        $users = await Models\DbtMdaUser::query($db)
            ->with(
                Models\DbtMdaUserRelations::posts
                    ->constrain(
                        $query ==> $query->select(#id, #title, #user_id),
                    )
                    ->with(
                        Models\DbtMdaPostRelations::comments
                            ->constrain(
                                $query ==>
                                    $query->select(#id, #content, #post_id),
                            )
                            ->with(Models\DbtMdaCommentRelations::tags),
                    ),
            )
            ->get();

        self::assertCount(4, $db->getQueryLog());
        self::assertCount(1, $users);
        self::assertTrue(
            $users[0]->relationLoaded(Models\DbtMdaUserRelations::posts),
        );
        $posts = $users[0]->getRelation(Models\DbtMdaUserRelations::posts);
        self::assertCount(2, $posts);
        foreach ($posts as $post) {
            self::assertSame(
                vec['id', 'title', 'user_id'],
                Vec\keys($post->getAttributes()),
            );
        }
        self::assertTrue(C\every(
            $posts,
            $post ==>
                $post->relationLoaded(Models\DbtMdaPostRelations::comments),
        ));
        $comments = self::comments($posts);
        self::assertCount(2, $comments);
        foreach ($comments as $comment) {
            self::assertSame(
                vec['id', 'content', 'post_id'],
                Vec\keys($comment->getAttributes()),
            );
        }
        self::assertTrue(C\every(
            $comments,
            $comment ==>
                $comment->relationLoaded(Models\DbtMdaCommentRelations::tags),
        ));
        self::assertCount(6, self::tags($comments));
    }

    public async function testItMixesWithDotNotation(): Awaitable<void> {
        $db = await self::seed();
        $db->enableQueryLog();
        $users = await Models\DbtMdaUser::query($db)
            ->with(
                Models\DbtMdaUserRelations::posts->with(
                    Models\DbtMdaPostRelations::comments,
                ),
                Models\DbtMdaUserRelations::posts->with(
                    Models\DbtMdaPostRelations::image,
                ),
            )
            ->get();

        self::assertCount(4, $db->getQueryLog());
        self::assertCount(1, $users);
        self::assertTrue(
            $users[0]->relationLoaded(Models\DbtMdaUserRelations::posts),
        );
        $posts = $users[0]->getRelation(Models\DbtMdaUserRelations::posts);
        self::assertCount(2, $posts);
        self::assertTrue(C\every(
            $posts,
            $post ==>
                $post->relationLoaded(Models\DbtMdaPostRelations::comments),
        ));
        self::assertCount(2, self::comments($posts));
        self::assertTrue(C\every(
            $posts,
            $post ==> $post->relationLoaded(Models\DbtMdaPostRelations::image),
        ));
        self::assertCount(
            2,
            Vec\map(
                $posts,
                $post ==> $post->getRelation(Models\DbtMdaPostRelations::image),
            ),
        );
    }

    public async function testItMixesConstraintsFromDotNotation(
    ): Awaitable<void> {
        $db = await self::seed();
        $db->enableQueryLog();
        $users = await Models\DbtMdaUser::query($db)
            ->with(
                Models\DbtMdaUserRelations::posts
                    ->constrain(
                        $query ==> $query->select(#id, #title, #user_id),
                    )
                    ->with(
                        Models\DbtMdaPostRelations::comments->constrain(
                            $query ==> $query
                                ->withCount(Models\DbtMdaCommentRelations::tags)
                                ->with(Models\DbtMdaCommentRelations::tags),
                        ),
                    ),
            )
            ->get();

        self::assertCount(4, $db->getQueryLog());
        self::assertCount(1, $users);
        self::assertTrue(
            $users[0]->relationLoaded(Models\DbtMdaUserRelations::posts),
        );
        $posts = $users[0]->getRelation(Models\DbtMdaUserRelations::posts);
        self::assertCount(2, $posts);
        foreach ($posts as $post) {
            self::assertArrayNotHasKey('content', $post->getAttributes());
        }
        self::assertTrue(C\every(
            $posts,
            $post ==>
                $post->relationLoaded(Models\DbtMdaPostRelations::comments),
        ));
        $comments = self::comments($posts);
        self::assertCount(2, $comments);
        foreach ($comments as $comment) {
            self::assertEquals(
                3,
                $comment->getAggregate(
                    Models\DbtMdaCommentRelations::tags->count(),
                ),
            );
        }
        self::assertTrue(C\every(
            $comments,
            $comment ==>
                $comment->relationLoaded(Models\DbtMdaCommentRelations::tags),
        ));
        self::assertCount(6, self::tags($comments));
    }

    private static function comments(
        vec<Models\DbtMdaPost> $posts,
    ): vec<Models\DbtMdaComment> {
        return Vec\flatten(Vec\map(
            $posts,
            $post ==> $post->getRelation(Models\DbtMdaPostRelations::comments),
        ));
    }

    private static function tags(
        vec<Models\DbtMdaComment> $comments,
    ): vec<Models\DbtMdaTag> {
        return Vec\flatten(Vec\map(
            $comments,
            $comment ==>
                $comment->getRelation(Models\DbtMdaCommentRelations::tags),
        ));
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        foreach (
            vec[
                Sql::raw(
                    'CREATE TABLE dbt_mda_users (id INTEGER PRIMARY KEY AUTOINCREMENT)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_mda_avatars (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_mda_posts (id INTEGER PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NOT NULL, content VARCHAR(255) NOT NULL, user_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_mda_images (id INTEGER PRIMARY KEY AUTOINCREMENT, post_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_mda_comments (id INTEGER PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NOT NULL, content VARCHAR(255) NOT NULL, post_id INTEGER NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_mda_tags (id INTEGER PRIMARY KEY AUTOINCREMENT, comment_id INTEGER NOT NULL)',
                ),
            ] as $ddl
        ) {
            await $db->execute($ddl);
        }
        $user = await Models\DbtMdaUser::create(shape(), $db);
        await $user->avatar()->create(shape());
        $posts = await $user->posts()->createMany(vec[
            shape('title' => '1. post title', 'content' => '1. post content'),
            shape('title' => '2. post title', 'content' => '2. post content'),
        ]);
        foreach ($posts as $post) {
            await $post->image()->create(shape());
        }
        $comments = vec[];
        foreach ($posts as $post) {
            $comments[] = await $post->comments()->create(shape(
                'title' => 'comment title',
                'content' => 'comment content',
            ));
        }
        for ($i = 0; $i < 3; $i++) {
            foreach ($comments as $comment) {
                await $comment->tags()->create(shape());
            }
        }
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_multi_dimensional_array_eager_loading_test(
): Awaitable<void> {
    await (new EloquentMultiDimensionalArrayEagerLoadingTest())->run();
}
