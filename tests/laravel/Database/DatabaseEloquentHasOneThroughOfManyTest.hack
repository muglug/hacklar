namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Eloquent\Relations\Relation;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasOneThroughOfManyTest.php.
 *
 * The models are the generated relation fixtures over an in-memory SQLite
 * database: a position (Laravel's user) reaches contracts (logins)
 * through users (intermediates). ofMany(), latestOfMany() and
 * oldestOfMany() take a typed column and direction instead of a column
 * name, aggregate and relation name. is() and isNot() are awaited. The
 * eager case drives the relation's own eager path, as generated eager
 * loaders do not take a one-of-many constraint.
 *
 * Left out:
 * - testItGuessesRelationName*, testRelationNameCanBeSet,
 *   testQualifyingSubSelectColumn and testItFailsWhenUsingInvalidAggregate:
 *   the rank is a window over a typed column, with no relation name,
 *   aggregate string or join alias.
 * - testCorrectLatestOfManyQuery, testCorrectLatestOfManyExistenceQuery,
 *   testEagerLoadingAppliesConstraints*, testJoinConstraints and
 *   testItJoinsOtherTableInSubQuery: the SQL differs (a ranked subquery
 *   rather than a grouped join).
 * - testGlobalScope*, testWithSoftDeletes, the multiple-aggregate cases,
 *   testHasNested, testWithHasNested, testHasCount, testWithExists*: they
 *   need relations defined with a rank (generated relations have none
 *   for through relations), soft-deleting fixtures or ofMany() with
 *   several aggregates.
 */
final class DatabaseEloquentHasOneThroughOfManyTest extends TestCase {
    // A position with two users; the second user's contract (id 1) is
    // older than the first user's (id 2) and has the later title.
    private static async function seed(
    ): Awaitable<(Connection, Models\RelPosition)> {
        $db = await relation_database();
        $position = await Models\RelPosition::create(
            shape('id' => 1, 'name' => 'President'),
            $db,
        );
        $first = await self::user($db, 1, 1);
        $last = await self::user($db, 2, 1);
        await $last->contract()->create(shape('id' => 1, 'title' => 'b'));
        await $first->contract()->create(shape('id' => 2, 'title' => 'a'));
        return tuple($db, $position);
    }

    private static function user(
        Connection $db,
        int $id,
        int $position,
    ): Awaitable<Models\RelUser> {
        return Models\RelUser::create(
            shape(
                'id' => $id,
                'email' => 'user'.$id.'@example.com',
                'country_id' => 0,
                'position_id' => $position,
            ),
            $db,
        );
    }

    public async function testItGetsCorrectResults(): Awaitable<void> {
        list($_, $position) = await self::seed();
        $relation = $position->contract()->latestOfMany();
        self::assertTrue($relation->isOneOfMany());
        $result = await $relation->getResults();
        self::assertSame(2, $result?->id);
    }

    public async function testItGetsCorrectResultsUsingShortcutMethod(
    ): Awaitable<void> {
        list($_, $position) = await self::seed();
        self::assertSame(
            1,
            (await $position->contract()->latestOfMany(#title)->getResults())
                ?->id,
        );
        self::assertSame(
            2,
            (
                await $position->contract()
                    ->ofMany(#title, \Hacklar\Direction::ASC)
                    ->getResults()
            )?->id,
        );
    }

    public async function testAggregate(): Awaitable<void> {
        list($_, $position) = await self::seed();
        self::assertSame(
            1,
            (await $position->contract()->oldestOfMany()->getResults())?->id,
        );
        self::assertSame(
            2,
            (await $position->contract()->oldestOfMany(#title)->getResults())
                ?->id,
        );
    }

    public async function testItEagerLoadsCorrectModels(): Awaitable<void> {
        list($db, $position) = await self::seed();
        $other = await Models\RelPosition::create(
            shape('id' => 2, 'name' => 'Engineer'),
            $db,
        );
        $user = await self::user($db, 3, 2);
        await $user->contract()->create(shape('id' => 3, 'title' => 'c'));
        await $user->contract()->create(shape('id' => 4, 'title' => 'd'));

        $relation = Relation::noConstraints(
            () ==> $position->contract()->latestOfMany(),
        );
        $relation->addEagerConstraints(vec[$position, $other]);
        $parents = $relation->match(
            vec[$position, $other],
            await $relation->getEager(),
            'contract',
        );
        self::assertSame(
            vec[2, 4],
            Vec\map(
                $parents,
                $parent ==> $parent
                    ->getRelation(Models\RelPositionRelations::contract)
                    ?->id,
            ),
        );
    }

    public async function testExists(): Awaitable<void> {
        list($_, $position) = await self::seed();
        self::assertFalse(
            await $position->contract()
                ->latestOfMany()
                ->getQuery()
                ->whereKey(1)
                ->exists(),
        );
        self::assertTrue(
            await $position->contract()
                ->latestOfMany()
                ->getQuery()
                ->whereKey(2)
                ->exists(),
        );
    }

    public async function testIsMethod(): Awaitable<void> {
        list($db, $position) = await self::seed();
        $older = await Models\RelContract::query($db)->findOrFail(1);
        $latest = await Models\RelContract::query($db)->findOrFail(2);
        self::assertFalse(await $position->contract()
            ->latestOfMany()
            ->is($older));
        self::assertTrue(await $position->contract()
            ->latestOfMany()
            ->is($latest));
    }

    public async function testIsNotMethod(): Awaitable<void> {
        list($db, $position) = await self::seed();
        $older = await Models\RelContract::query($db)->findOrFail(1);
        $latest = await Models\RelContract::query($db)->findOrFail(2);
        self::assertTrue(
            await $position->contract()->latestOfMany()->isNot($older),
        );
        self::assertFalse(
            await $position->contract()->latestOfMany()->isNot($latest),
        );
    }

    public async function testIsMethodComparesTheFarParent(): Awaitable<void> {
        list($db, $position) = await self::seed();
        $other = await Models\RelPosition::create(
            shape('id' => 2, 'name' => 'Engineer'),
            $db,
        );
        $user = await self::user($db, 3, 2);
        $otherContract = await $user->contract()
            ->create(shape('id' => 3, 'title' => 'c'));
        $contract = await Models\RelContract::query($db)->findOrFail(2);
        self::assertTrue(await $position->contract()
            ->latestOfMany()
            ->is($contract));
        self::assertFalse(
            await $position->contract()->latestOfMany()->is($otherContract),
        );
        self::assertTrue(
            await $other->contract()->latestOfMany()->is($otherContract),
        );
        self::assertFalse(await $other->contract()
            ->latestOfMany()
            ->is($contract));
    }

    public async function testGet(): Awaitable<void> {
        list($_, $position) = await self::seed();
        $latest = await $position->contract()->latestOfMany()->get();
        self::assertSame(vec[2], Vec\map($latest, $contract ==> $contract->id));
        self::assertCount(
            0,
            await $position->contract()
                ->latestOfMany()
                ->getQuery()
                ->whereKey(1)
                ->get(),
        );
    }

    public async function testCount(): Awaitable<void> {
        list($_, $position) = await self::seed();
        self::assertSame(
            1,
            await $position->contract()->latestOfMany()->getQuery()->count(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_has_one_through_of_many_test(
): Awaitable<void> {
    await (new DatabaseEloquentHasOneThroughOfManyTest())->run();
}
