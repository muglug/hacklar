namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\RelationNotFoundException;
use type Illuminate\Database\Eloquent\Relations\Relation;

/**
 * Ports of the eager-loading and constraint cases of laravel/framework
 * tests/Database/DatabaseEloquentRelationTest.php,
 * DatabaseEloquentHasManyTest.php and DatabaseEloquentBelongsToTest.php.
 *
 * The relations are the generated relation fixtures over an in-memory
 * SQLite database instead of mocked builders, so each case checks the rows
 * an eager query returns and the relations match() sets, not the builder
 * calls. Hack-forced differences:
 *
 * - initRelation() and match() name the relation, which resolves to the
 *   parent's generated relation label (setRelationNamed()); an unknown
 *   name throws RelationNotFoundException, as Laravel's setRelation test
 *   expects for a missing relation.
 * - noConstraints() runs its callback synchronously: the relation is built
 *   inside it and queried after.
 * - Through relations read their intermediate rows in getEager(), since
 *   related rows are selected by a key subquery instead of a join.
 *
 * Left out: the mocked touch cases (covered by the integration tests), the
 * morph map cases with numeric arrays (buildMorphMapFromModels needs an
 * executor, and morphMap() takes an alias map), the macro cases (relations
 * have no macros), withDefault() array and closure variants (covered by the
 * BelongsTo integration test), and the string and enum key variants
 * (fixture keys are integers).
 */
final class DatabaseEloquentRelationEagerTest extends TestCase {
    public async function testSetRelationFail(): Awaitable<void> {
        $db = await self::database();
        $user = await self::user($db, 1);
        self::assertThrows(
            RelationNotFoundException::class,
            () ==> $user->setRelationNamed('missing', vec[]),
        );
    }

    public async function testNoConstraintsSkipsTheParentConstraint(
    ): Awaitable<void> {
        $db = await self::database();
        $one = await self::user($db, 1);
        await self::user($db, 2);
        await self::post($db, 1, 1);
        await self::post($db, 2, 2);

        self::assertSame(vec[1], await $one->posts()->pluck(#id));
        $relation = Relation::noConstraints(() ==> $one->posts());
        self::assertSame(vec[1, 2], await $relation->orderBy(#id)->pluck(#id));
        $nested = Relation::noConstraints(
            () ==> Relation::withConstraints(() ==> $one->posts()),
        );
        self::assertSame(vec[1], await $nested->pluck(#id));
        self::assertSame(
            vec[1],
            await Relation::noConstraintsForRelation(
                () ==> Relation::withConstraintsForNestedRelation(
                    () ==> $one->posts(),
                ),
            )->pluck(#id),
        );
        // The flag is restored after the callback.
        self::assertSame(vec[1], await $one->posts()->pluck(#id));
    }

    public async function testHasManyRelationIsProperlyInitialized(
    ): Awaitable<void> {
        $db = await self::database();
        $user = await self::user($db, 1);
        $relation = $user->posts();
        self::assertSame(
            vec[$user],
            $relation->initRelation(vec[$user], 'posts'),
        );
        self::assertSame(
            vec[],
            $user->getRelation(Models\RelUserRelations::posts),
        );
    }

    public async function testHasManyEagerConstraintsAndMatching(
    ): Awaitable<void> {
        $db = await self::database();
        $one = await self::user($db, 1);
        $two = await self::user($db, 2);
        $three = await self::user($db, 3);
        await self::post($db, 1, 1);
        await self::post($db, 2, 2);
        await self::post($db, 3, 2);
        await self::post($db, 4, 4);

        $models = vec[$one, $two, $three];
        $relation = Relation::noConstraints(() ==> $one->posts());
        $relation->addEagerConstraints($models);
        $results = await $relation->getEager();
        self::assertSame(
            vec[1, 2, 3],
            Vec\sort(Vec\map($results, $post ==> $post->id)),
        );

        $relation->initRelation($models, 'posts');
        self::assertSame($models, $relation->match($models, $results, 'posts'));
        self::assertSame(
            vec[1],
            self::ids($one->getRelation(Models\RelUserRelations::posts)),
        );
        self::assertSame(
            vec[2, 3],
            self::ids($two->getRelation(Models\RelUserRelations::posts)),
        );
        self::assertSame(
            vec[],
            $three->getRelation(Models\RelUserRelations::posts),
        );
    }

    public async function testEagerConstraintsWithNoKeysLoadNothing(
    ): Awaitable<void> {
        $db = await self::database();
        $user = await self::user($db, 1);
        await self::post($db, 1, 1);
        $relation = Relation::noConstraints(() ==> $user->posts());
        $relation->addEagerConstraints(vec[]);
        self::assertSame(vec[], await $relation->getEager());
    }

    public async function testHasOneMatchesOneModel(): Awaitable<void> {
        $db = await self::database();
        $one = await self::user($db, 1);
        $two = await self::user($db, 2);
        await Models\RelContract::create(
            shape('id' => 1, 'user_id' => 1, 'title' => 'First'),
            $db,
        );

        $models = vec[$one, $two];
        $relation = Relation::noConstraints(() ==> $one->contract());
        $relation->addEagerConstraints($models);
        $relation->initRelation($models, 'contract');
        $relation->match($models, await $relation->getEager(), 'contract');

        self::assertSame(
            1,
            $one->getRelation(Models\RelUserRelations::contract)?->id,
        );
        self::assertNull($two->getRelation(Models\RelUserRelations::contract));
    }

    public async function testBelongsToEagerConstraintsAndMatching(
    ): Awaitable<void> {
        $db = await self::database();
        await self::user($db, 1);
        await self::user($db, 2);
        $first = await self::post($db, 1, 1);
        $second = await self::post($db, 2, 2);
        $third = await self::post($db, 3, 1);
        $orphan = await self::post($db, 4, 9);

        $models = vec[$first, $second, $third, $orphan];
        $relation = Relation::noConstraints(() ==> $first->user());
        $relation->addEagerConstraints($models);
        $results = await $relation->getEager();
        self::assertSame(
            vec[1, 2],
            Vec\sort(Vec\map($results, $user ==> $user->id)),
        );

        self::assertSame($models, $relation->initRelation($models, 'user'));
        $relation->match($models, $results, 'user');
        self::assertSame(
            1,
            $first->getRelation(Models\RelPostRelations::user)?->id,
        );
        self::assertSame(
            2,
            $second->getRelation(Models\RelPostRelations::user)?->id,
        );
        self::assertSame(
            1,
            $third->getRelation(Models\RelPostRelations::user)?->id,
        );
        self::assertNull($orphan->getRelation(Models\RelPostRelations::user));
    }

    public async function testIdsInEagerConstraintsCanBeZero(
    ): Awaitable<void> {
        $db = await self::database();
        await self::user($db, 0);
        $post = await self::post($db, 1, 0);
        $relation = Relation::noConstraints(() ==> $post->user());
        $relation->addEagerConstraints(vec[$post]);
        self::assertSame(
            vec[0],
            Vec\map(await $relation->getEager(), $user ==> $user->id),
        );
    }

    public async function testHasManyThroughEagerMatching(): Awaitable<void> {
        $db = await self::database();
        $usa = await Models\RelCountry::create(
            shape('id' => 1, 'name' => 'United States', 'shortname' => 'us'),
            $db,
        );
        $uk = await Models\RelCountry::create(
            shape('id' => 2, 'name' => 'United Kingdom', 'shortname' => 'uk'),
            $db,
        );
        await self::user($db, 1, 1);
        await self::user($db, 2, 1);
        await self::post($db, 1, 1);
        await self::post($db, 2, 2);

        $models = vec[$usa, $uk];
        $relation = Relation::noConstraints(() ==> $usa->posts());
        $relation->addEagerConstraints($models);
        $relation->initRelation($models, 'posts');
        $relation->match($models, await $relation->getEager(), 'posts');

        self::assertSame(
            vec[1, 2],
            self::ids($usa->getRelation(Models\RelCountryRelations::posts)),
        );
        self::assertSame(
            vec[],
            $uk->getRelation(Models\RelCountryRelations::posts),
        );
    }

    public async function testHasOneThroughEagerMatching(): Awaitable<void> {
        $db = await self::database();
        $position = await Models\RelPosition::create(
            shape('id' => 1, 'name' => 'Developer'),
            $db,
        );
        $empty = await Models\RelPosition::create(
            shape('id' => 2, 'name' => 'Manager'),
            $db,
        );
        await Models\RelUser::create(
            shape(
                'id' => 1,
                'email' => 'one@example.com',
                'country_id' => 0,
                'position_id' => 1,
            ),
            $db,
        );
        await Models\RelContract::create(
            shape('id' => 1, 'user_id' => 1, 'title' => 'First'),
            $db,
        );

        $models = vec[$position, $empty];
        $relation = Relation::noConstraints(() ==> $position->contract());
        $relation->addEagerConstraints($models);
        $relation->initRelation($models, 'contract');
        $relation->match($models, await $relation->getEager(), 'contract');

        self::assertSame(
            1,
            $position->getRelation(Models\RelPositionRelations::contract)?->id,
        );
        self::assertNull(
            $empty->getRelation(Models\RelPositionRelations::contract),
        );
    }

    public async function testRelationExistenceQueries(): Awaitable<void> {
        $db = await self::database();
        $one = await self::user($db, 1);
        await self::user($db, 2);
        $post = await self::post($db, 1, 1);

        self::assertSame(
            vec[1],
            await Models\RelUser::query($db)
                ->addWhereExistsQuery(
                    $one->posts()->getRelationExistenceQuery(
                        Models\RelPost::query($db),
                        Models\RelUser::query($db),
                    ),
                )
                ->pluck(#id),
        );
        self::assertSame(
            vec[1],
            await Models\RelPost::query($db)
                ->addWhereExistsQuery(
                    $post->user()->getRelationExistenceQuery(
                        Models\RelUser::query($db),
                        Models\RelPost::query($db),
                    ),
                )
                ->pluck(#id),
        );
        self::assertSame(
            'rel_posts.user_id',
            $one->posts()->getExistenceCompareKey(),
        );
        self::assertSame(
            'rel_users.id',
            $post->user()->getExistenceCompareKey(),
        );
    }

    public async function testQueryHelpers(): Awaitable<void> {
        $db = await self::database();
        $user = await self::user($db, 1);
        await self::post($db, 1, 1);
        await self::post($db, 2, 1);

        $relation = $user->posts();
        self::assertFalse($relation->newModelInstance()->exists);
        self::assertSame(2, await $relation->getCountForPagination());
        self::assertSame(vec[1, 2], Vec\sort(await $relation->modelKeys()));
        self::assertSame(
            2,
            await $relation->rawUpdate(shape('title' => 'Renamed')),
        );
        self::assertSame(
            vec['Renamed', 'Renamed'],
            await $user->posts()->pluck(#title),
        );
        $relation->setQuery(Models\RelPost::query($db)->where(#id, 2));
        self::assertSame(vec[2], await $relation->pluck(#id));
        self::assertSame(1, await $user->posts()->where(#id, 1)->delete());
        self::assertSame(vec[2], await $user->posts()->pluck(#id));
    }

    private static function ids(vec<Models\RelPost> $posts): vec<int> {
        return Vec\sort(Vec\map($posts, $post ==> $post->id));
    }

    private static async function database(): Awaitable<Connection> {
        return await relation_database();
    }

    private static async function user(
        Connection $db,
        int $id,
        int $country = 0,
    ): Awaitable<Models\RelUser> {
        return await Models\RelUser::create(
            shape(
                'id' => $id,
                'email' => 'user'.$id.'@example.com',
                'country_id' => $country,
                'position_id' => 0,
            ),
            $db,
        );
    }

    private static async function post(
        Connection $db,
        int $id,
        int $user,
    ): Awaitable<Models\RelPost> {
        return await Models\RelPost::create(
            shape('id' => $id, 'user_id' => $user, 'title' => 'Post '.$id),
            $db,
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_relation_eager_test(
): Awaitable<void> {
    await (new DatabaseEloquentRelationEagerTest())->run();
}
