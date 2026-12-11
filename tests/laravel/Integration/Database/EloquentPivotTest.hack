namespace Hacklar\Test\Laravel\Integration\Database;

use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentPivotTest.php.
 *
 * The models are the generated DbtPvt* fixtures; the collaborators,
 * contributors and subscriptions relations set the generator's "using"
 * option, Laravel's using() with a custom pivot class. Related models are
 * not hydrated with a pivot attribute, so the pivots are the relation's
 * newExistingPivot() of its pivot rows. The active and inactive
 * subscriptions are the subscriptions relation with withPivotValue(), as
 * upstream declares them. The collaborators pivot has a composite primary
 * key (user_id, project_id), so it has no single key; Laravel's table has
 * none.
 */
final class EloquentPivotTest extends TestCase {
    public async function testPivotConvenientHelperReturnExpectedResult(
    ): Awaitable<void> {
        $db = await pivot_database();
        $user = await pivot_user($db, 'taylor@laravel.com');
        $user2 = await pivot_user($db, 'ralph@ralphschindler.com');
        $project = await pivot_project($db, 'Test Project');

        await $project->contributors()->attach($db, keyset[$user->id]);
        await $project->collaborators()->attach($db, keyset[$user2->id]);

        $contributors = $project->contributors();
        $pivot = $contributors->newExistingPivot(
            (await $contributors->newPivotQuery()->get($db))[0],
        );
        self::assertEquals(1, $pivot->getKey());
        self::assertEquals(1, $pivot->getQueueableId());
        self::assertSame('user_id', $pivot->getRelatedKey());
        self::assertSame('project_id', $pivot->getForeignKey());

        $collaborators = $project->collaborators();
        $pivot = $collaborators->newExistingPivot(
            (await $collaborators->newPivotQuery()->get($db))[0],
        );
        self::assertSame('project_id:1:user_id:2', $pivot->getQueueableId());
        self::assertSame('user_id', $pivot->getRelatedKey());
        self::assertSame('project_id', $pivot->getForeignKey());
    }

    public async function testPivotValuesCanBeSetFromRelationDefinition(
    ): Awaitable<void> {
        $db = await pivot_database();
        $user = await pivot_user($db, 'taylor@laravel.com');
        $active = await pivot_project($db, 'Active Project');
        $inactive = await pivot_project($db, 'Inactive Project');

        $activeSubscriptions = () ==> $user->subscriptions()
            ->withPivotValue('status', 'active');
        $inactiveSubscriptions = () ==> $user->subscriptions()
            ->withPivotValue('status', 'inactive');

        self::assertSame('active', $activeSubscriptions()->newPivot()->status);
        self::assertSame(
            'inactive',
            $inactiveSubscriptions()->newPivot()->status,
        );

        await $activeSubscriptions()->attach($db, keyset[$active->id]);
        await $inactiveSubscriptions()->attach($db, keyset[$inactive->id]);

        self::assertSame(
            vec['Active Project'],
            Vec\map(
                await $activeSubscriptions()->get(),
                $project ==> $project->name,
            ),
        );
        $relation = $inactiveSubscriptions();
        $pivots = Vec\map(
            await $relation->newPivotQuery()->get($db),
            $row ==> $relation->newExistingPivot($row),
        );
        self::assertSame(
            vec['inactive'],
            Vec\map($pivots, $pivot ==> $pivot->status),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_pivot_test(
): Awaitable<void> {
    await (new EloquentPivotTest())->run();
}
