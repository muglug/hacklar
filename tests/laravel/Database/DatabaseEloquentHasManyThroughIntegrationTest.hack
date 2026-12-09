namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\ModelNotFoundException;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasManyThroughIntegrationTest.php.
 *
 * The models are the generated relation fixtures (RelCountry, RelUser,
 * RelPost) over an in-memory SQLite database. The relation constrains the
 * related query with a key subquery instead of a join, so related models
 * carry only their own columns: the column-list assertions check the
 * post's attributes without Laravel's laravel_through_key. Relation lookups
 * take one primary key value, so find([1, 2]) is written as findMany().
 * Callbacks are async, and cursor() and lazy() are async generators.
 *
 * Left out:
 * - testItLoadsADefaultHasManyThroughRelation and the custom intermediate
 *   and local key variants: generated relations always name every key.
 * - testWithWhereHasOnARelationWithCustomIntermediateAndLocalKey:
 *   withWhereHas is not ported.
 * - testOnlyProperColumnsAreSelectedIfProvided: first() takes no column list.
 * - testFindOrFailWithMany*, testFindOrFailAndFindOrWithEnumIds and
 *   testFindOrMethodWithMany*: findOrFail() and findOr() take one key.
 * - testIntermediateSoftDeletesAreIgnored, testTouch*: the intermediate
 *   table has no soft-delete scope and relation touch() is the builder's.
 */
final class DatabaseEloquentHasManyThroughIntegrationTest extends TestCase {
    public async function testItLoadsAHasManyThroughRelationWithCustomKeys(
    ): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)->firstOrFail();
        $posts =
            await $country->getRelationValue(Models\RelCountryRelations::posts);

        self::assertSame('A title', $posts[0]->title);
        self::assertCount(2, $posts);
    }

    public async function testEagerLoadingARelationWithCustomIntermediateAndLocalKey(
    ): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)
            ->with(Models\RelCountryRelations::posts)
            ->firstOrFail();
        $posts = $country->getRelation(Models\RelCountryRelations::posts);

        self::assertSame('A title', $posts[0]->title);
        self::assertCount(2, $posts);
    }

    public async function testWhereHasOnARelationWithCustomIntermediateAndLocalKey(
    ): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)
            ->whereHas(
                Models\RelCountryRelations::posts,
                $query ==> $query->where(#title, 'A title'),
            )
            ->get();

        self::assertCount(1, $country);
    }

    public async function testFindMethod(): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)->firstOrFail();
        $post = await $country->posts()->find(1);

        self::assertNotNull($post);
        self::assertSame('A title', $post?->title);
        self::assertNull(await $country->posts()->find(3));
    }

    public async function testFindManyMethod(): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)->firstOrFail();

        self::assertCount(2, await $country->posts()->findMany(vec[1, 2]));
    }

    public async function testFirstOrFailThrowsAnException(): Awaitable<void> {
        $db = await relation_database();
        await self::country($db, 1, 'United States of America', 'us');
        await self::user($db, 1, 1, 'taylorotwell@gmail.com');
        $country = await Models\RelCountry::query($db)->firstOrFail();

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $country->posts()->firstOrFail(),
            'No query results for model ['.nameof Models\RelPost.'].',
        );
    }

    public async function testFindOrFailThrowsAnException(): Awaitable<void> {
        $db = await relation_database();
        await self::country($db, 1, 'United States of America', 'us');
        await self::user($db, 1, 1, 'taylorotwell@gmail.com');
        $country = await Models\RelCountry::query($db)->firstOrFail();

        await self::assertThrowsAsync(
            ModelNotFoundException::class,
            () ==> $country->posts()->findOrFail(1),
            'No query results for model ['.nameof Models\RelPost.'] 1',
        );
    }

    public async function testFindOrNewReturnsTheRelatedModel(
    ): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $post = await $country->posts()->findOrNew(5);
        self::assertTrue($post->exists);
        self::assertSame(5, $post->id);
        self::assertSame('Example2 title1', $post->title);

        $post = await $country->posts()->findOrNew(1);
        self::assertFalse($post->exists);
        self::assertInstanceOf(Models\RelPost::class, $post);
    }

    public async function testFindOrMethod(): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)->firstOrFail();

        $result = await $country->posts()
            ->findOr(1, async () ==> new Models\RelPost($db));
        self::assertSame('A title', $result->title);

        $missing = new Models\RelPost($db);
        $result = await $country->posts()->findOr(3, async () ==> $missing);
        self::assertSame($missing, $result);
    }

    public async function testFirstRetrievesFirstRecord(): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)->firstOrFail();
        $post = await $country->posts()->first();

        self::assertNotNull($post);
        self::assertSame('A title', $post?->title);
    }

    public async function testAllColumnsAreRetrievedByDefault(
    ): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)->firstOrFail();
        $post = await $country->posts()->first();

        self::assertSame(
            vec['id', 'user_id', 'title'],
            Vec\keys($post?->getAttributes() ?? dict[]),
        );
    }

    public async function testChunkReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $chunks = new Ref(0);
        await $country->posts()->chunk(10, async ($posts, $_page) ==> {
            $chunks->value++;
            self::assertSame(
                vec['id', 'user_id', 'title'],
                Vec\keys(C\firstx($posts)->getAttributes()),
            );
            return null;
        });
        self::assertSame(1, $chunks->value);
    }

    public async function testChunkMapReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $posts = await $country->posts()
            ->chunkMap(async $post ==> tuple($post->id, $post->title), 2);

        self::assertSame(
            vec[
                tuple(3, 'Example1 title1'),
                tuple(4, 'Example1 title2'),
                tuple(5, 'Example2 title1'),
                tuple(6, 'Example2 title2'),
                tuple(7, 'Example3 title1'),
                tuple(8, 'Example3 title2'),
            ],
            $posts,
        );
    }

    public async function testChunkById(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $i = new Ref(0);
        $count = new Ref(0);
        await $country->posts()->chunkById(
            2,
            async ($posts, $_page) ==> {
                $i->value++;
                $count->value += C\count($posts);
                return null;
            },
            #id,
        );

        self::assertSame(3, $i->value);
        self::assertSame(6, $count->value);
    }

    public async function testCursorReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $titles = vec[];
        foreach ($country->posts()->cursor() await as $post) {
            self::assertSame(
                vec['id', 'user_id', 'title'],
                Vec\keys($post->getAttributes()),
            );
            $titles[] = $post->title;
        }
        self::assertCount(6, $titles);
    }

    public async function testEachReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $seen = new Ref(0);
        await $country->posts()->each(async ($post, $_index) ==> {
            $seen->value++;
            self::assertSame(
                vec['id', 'user_id', 'title'],
                Vec\keys($post->getAttributes()),
            );
            return null;
        });
        self::assertSame(6, $seen->value);
    }

    public async function testEachByIdReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $ids = new Ref(vec[]);
        await $country->posts()->eachById(
            async ($post, $_index) ==> {
                $ids->value[] = $post->id;
                return null;
            },
            1000,
            #id,
        );
        self::assertSame(vec[3, 4, 5, 6, 7, 8], $ids->value);
    }

    public async function testLazyReturnsCorrectModels(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $seen = 0;
        foreach ($country->posts()->lazy(10) await as $post) {
            $seen++;
            self::assertSame(
                vec['id', 'user_id', 'title'],
                Vec\keys($post->getAttributes()),
            );
        }
        self::assertSame(6, $seen);
    }

    public async function testLazyById(): Awaitable<void> {
        $db = await self::seedData();
        await self::seedDataExtended($db);
        $country = await Models\RelCountry::find(2, $db);
        invariant($country is nonnull, 'Seeded country');

        $i = 0;
        foreach ($country->posts()->lazyById(2, #id) await as $_post) {
            $i++;
        }
        self::assertSame(6, $i);
    }

    public async function testEagerLoadingLoadsRelatedModelsCorrectly(
    ): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)
            ->with(Models\RelCountryRelations::posts)
            ->firstOrFail();
        $posts = $country->getRelation(Models\RelCountryRelations::posts);

        self::assertSame('us', $country->shortname);
        self::assertSame('A title', $posts[0]->title);
        self::assertCount(2, $posts);
    }

    public async function testAllRelatedIds(): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)->firstOrFail();

        self::assertSame(vec[1, 2], await $country->posts()->allRelatedIds());
    }

    // From tests/Integration/Database/EloquentHasManyThroughTest.php.
    public async function testOne(): Awaitable<void> {
        $db = await self::seedData();
        $country = await Models\RelCountry::query($db)->firstOrFail();
        $post = await $country->posts()->orderBy(#id)->one()->getResults();

        self::assertSame(1, $post?->id);
    }

    public async function testKeyAccessors(): Awaitable<void> {
        $db = await relation_database();
        $country =
            await self::country($db, 1, 'United States of America', 'us');
        $relation = $country->posts();

        self::assertSame($country, $relation->getFarParent());
        self::assertSame('rel_users', $relation->getThroughTable());
        self::assertFalse($relation->throughParentSoftDeletes());
        self::assertSame('country_id', $relation->getFirstKeyName());
        self::assertSame(
            'rel_users.country_id',
            $relation->getQualifiedFirstKeyName(),
        );
        self::assertSame('user_id', $relation->getForeignKeyName());
        self::assertSame(
            'rel_posts.user_id',
            $relation->getQualifiedForeignKeyName(),
        );
        self::assertSame(
            'rel_posts.user_id',
            $relation->getQualifiedFarKeyName(),
        );
        self::assertSame('id', $relation->getLocalKeyName());
        self::assertSame(
            'rel_countries.id',
            $relation->getQualifiedLocalKeyName(),
        );
        self::assertSame('id', $relation->getSecondLocalKeyName());
        self::assertSame(
            'rel_users.id',
            $relation->getQualifiedParentKeyName(),
        );
        self::assertSame(Models\RelPost::class, $relation->getRelatedClass());
        self::assertNull($relation->relatedUpdatedAt());
        self::assertSame(vec[], await (new Models\RelCountry($db))->posts()
            ->getResults());
    }

    private static async function country(
        Connection $db,
        int $id,
        string $name,
        string $shortname,
    ): Awaitable<Models\RelCountry> {
        return await Models\RelCountry::create(
            shape('id' => $id, 'name' => $name, 'shortname' => $shortname),
            $db,
        );
    }

    private static async function user(
        Connection $db,
        int $id,
        int $country,
        string $email,
    ): Awaitable<Models\RelUser> {
        return await Models\RelUser::create(
            shape(
                'id' => $id,
                'email' => $email,
                'country_id' => $country,
                'position_id' => 0,
            ),
            $db,
        );
    }

    private static async function seedData(): Awaitable<Connection> {
        $db = await relation_database();
        await self::country($db, 1, 'United States of America', 'us');
        $user = await self::user($db, 1, 1, 'taylorotwell@gmail.com');
        await $user->posts()->createMany(vec[
            shape('id' => 1, 'title' => 'A title'),
            shape('id' => 2, 'title' => 'Another title'),
        ]);
        return $db;
    }

    private static async function seedDataExtended(
        Connection $db,
    ): Awaitable<void> {
        await self::country($db, 2, 'United Kingdom', 'uk');
        foreach (vec[2, 3, 4] as $user) {
            $n = $user - 1;
            $model = await self::user($db, $user, 2, 'example'.$n.'@gmail.com');
            await $model->posts()->createMany(vec[
                shape('id' => 2 * $user - 1, 'title' => 'Example'.$n.' title1'),
                shape('id' => 2 * $user, 'title' => 'Example'.$n.' title2'),
            ]);
        }
    }
}

<<__EntryPoint>>
async function laravel_database_has_many_through_integration_test(
): Awaitable<void> {
    await (new DatabaseEloquentHasManyThroughIntegrationTest())->run();
}
