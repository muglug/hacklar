namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Direction;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentHasOneOfManyTest.php.
 *
 * The users, logins and states are the fixtures DbtOoUser, DbtOoLogin and
 * DbtOoState over an in-memory SQLite database. latestLogin,
 * latestUpdatedState and oldestUpdatedState are has_one_of_many
 * relations; Laravel's ofMany() with no column ranks by the key, as
 * latestLogin's order_by id does.
 *
 * Hack-forced differences:
 * - The retrieved listener is DbtOoLogin::retrieved(), as Laravel's
 *   eloquent.retrieved wildcard filtered to Login.
 * - The two-aggregate relations are the generated one-of-many relations
 *   re-ranked with ofManyColumns(), which is lazy only; the generator's
 *   has_one_of_many option takes one order column. The eager two-column
 *   case is left out.
 *
 * Left out:
 * - testItEagerLoadsSpecificColumns: 'latest_login:id,user_id' column
 *   selection has no typed eager-load form; generated models always load
 *   every column.
 */
final class EloquentHasOneOfManyTest extends TestCase {
    private static int $retrievedLogins = 0;

    public async function testItOnlyEagerLoadsRequiredModels(
    ): Awaitable<void> {
        $db = await integration_database();
        self::$retrievedLogins = 0;
        Models\DbtOoLogin::retrieved($_ ==> {
            self::$retrievedLogins++;
            return null;
        });

        for ($i = 0; $i < 2; $i++) {
            $user = await Models\DbtOoUser::create($db, shape());
            await $user->latestLogin()->create(shape());
            await $user->latestLogin()->create(shape());
        }
        self::$retrievedLogins = 0;
        await Models\DbtOoUser::query($db)
            ->with(Models\DbtOoUserRelations::latestLogin)
            ->get();

        self::assertSame(2, self::$retrievedLogins);
    }

    public async function testItGetsCorrectResultUsingAtLeastTwoAggregatesDistinctFromId(
    ): Awaitable<void> {
        $db = await integration_database();
        $user = await Models\DbtOoUser::create($db, shape());
        $latestState = await $user->states()->create(shape(
            'state' => 'state',
            'type' => 'type',
            'created_at' => '2023-01-01 00:00:00',
            'updated_at' => '2023-01-03 00:00:00',
        ));
        $oldestState = await $user->states()->create(shape(
            'state' => 'state',
            'type' => 'type',
            'created_at' => '2023-01-01 00:00:00',
            'updated_at' => '2023-01-02 00:00:00',
        ));

        self::assertSame(
            $oldestState->id,
            (await $user->oldestUpdatedState()->getResults())?->id,
        );
        self::assertSame(
            $oldestState->id,
            (
                await $user->oldestUpdatedState()
                    ->ofManyColumns(vec[
                        tuple(
                            Models\DbtOoStateFields::updated_at,
                            Direction::ASC,
                        ),
                        tuple(
                            Models\DbtOoStateFields::created_at,
                            Direction::ASC,
                        ),
                    ])
                    ->getResults()
            )?->id,
        );

        $users = await Models\DbtOoUser::query($db)
            ->with(Models\DbtOoUserRelations::latestUpdatedState)
            ->get();
        self::assertSame(
            $latestState->id,
            $users[0]
                ->getRelation(Models\DbtOoUserRelations::latestUpdatedState)
                ?->id,
        );
        self::assertSame(
            $latestState->id,
            (
                await $users[0]->latestUpdatedState()
                    ->ofManyColumns(vec[
                        tuple(
                            Models\DbtOoStateFields::updated_at,
                            Direction::DESC,
                        ),
                        tuple(
                            Models\DbtOoStateFields::created_at,
                            Direction::DESC,
                        ),
                    ])
                    ->getResults()
            )?->id,
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_has_one_of_many_test(
): Awaitable<void> {
    await (new EloquentHasOneOfManyTest())->run();
}
