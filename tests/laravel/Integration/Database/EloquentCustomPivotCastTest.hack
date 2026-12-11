namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentCustomPivotCastTest.php.
 *
 * The models are the generated DbtPvt* fixtures; collaborators uses the
 * DbtPvtCollaborator custom pivot, whose JSON permissions column has the
 * array cast. attach() and the per-id attachWithAttributes() and
 * syncWithAttributes() (Laravel's attach([id => attributes]) and
 * sync([id => attributes])) store attribute values through the pivot's
 * casts, as Laravel's forceFill() on the custom pivot does. The pivots are
 * read back as the relation's newExistingPivot() of its pivot rows, and the
 * cast value from toArray().
 *
 * Left out:
 * - testDefaultAttributesAreRespectedAndCastsAreRespected: generated
 *   models have no default attribute values (Laravel's $attributes).
 */
final class EloquentCustomPivotCastTest extends TestCase {
    private static async function seed(
    ): Awaitable<(Connection, Models\DbtPvtProject, int, int)> {
        $db = await pivot_database();
        $user = await pivot_user($db, 'taylor@laravel.com');
        $user2 = await pivot_user($db, 'mohamed@laravel.com');
        $project = await pivot_project($db, 'Test Project');
        return tuple($db, $project, $user->id, $user2->id);
    }

    // The permissions of each collaborator pivot, in user order.
    private static async function permissions(
        Connection $db,
        Models\DbtPvtProject $project,
    ): Awaitable<vec<mixed>> {
        $project = await $project->fresh();
        invariant($project is nonnull, 'The project exists');
        $relation = $project->collaborators();
        $rows = await $relation->newPivotQuery()
            ->orderBy(\Hacklar\Sql::identifier('user_id'))
            ->get($db);
        return Vec\map(
            $rows,
            $row ==> $relation->newExistingPivot($row)
                ->toArray()['permissions'] ??
                null,
        );
    }

    public async function testCastsAreRespectedOnAttach(): Awaitable<void> {
        list($db, $project, $user, $_) = await self::seed();

        await $project->collaborators()->attach(
            $db,
            keyset[$user],
            dict['permissions' => dict['foo' => 'bar']],
        );

        self::assertEquals(
            vec[dict['foo' => 'bar']],
            await self::permissions($db, $project),
        );
    }

    public async function testCastsAreRespectedOnAttachArray(
    ): Awaitable<void> {
        list($db, $project, $user, $user2) = await self::seed();

        await $project->collaborators()->attachWithAttributes($db, dict[
            $user => dict['permissions' => dict['foo' => 'bar']],
            $user2 => dict['permissions' => dict['baz' => 'bar']],
        ]);

        self::assertEquals(
            vec[dict['foo' => 'bar'], dict['baz' => 'bar']],
            await self::permissions($db, $project),
        );
    }

    public async function testCastsAreRespectedOnSync(): Awaitable<void> {
        list($db, $project, $user, $_) = await self::seed();

        await $project->collaborators()->syncWithAttributes($db, dict[
            $user => dict['permissions' => dict['foo' => 'bar']],
        ]);

        self::assertEquals(
            vec[dict['foo' => 'bar']],
            await self::permissions($db, $project),
        );
    }

    public async function testCastsAreRespectedOnSyncArray(): Awaitable<void> {
        list($db, $project, $user, $user2) = await self::seed();

        await $project->collaborators()->syncWithAttributes($db, dict[
            $user => dict['permissions' => dict['foo' => 'bar']],
            $user2 => dict['permissions' => dict['baz' => 'bar']],
        ]);

        self::assertEquals(
            vec[dict['foo' => 'bar'], dict['baz' => 'bar']],
            await self::permissions($db, $project),
        );
    }

    public async function testCastsAreRespectedOnSyncArrayWhileUpdatingExisting(
    ): Awaitable<void> {
        list($db, $project, $user, $user2) = await self::seed();

        await $project->collaborators()->attachWithAttributes($db, dict[
            $user => dict['permissions' => dict['foo' => 'bar']],
            $user2 => dict['permissions' => dict['baz' => 'bar']],
        ]);
        $changes = await $project->collaborators()
            ->syncWithAttributes($db, dict[
                $user => dict['permissions' => dict['foo1' => 'bar1']],
                $user2 => dict['permissions' => dict['baz2' => 'bar2']],
            ]);

        self::assertEquals(vec[$user, $user2], $changes['updated']);
        self::assertEquals(
            vec[dict['foo1' => 'bar1'], dict['baz2' => 'bar2']],
            await self::permissions($db, $project),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_custom_pivot_cast_test(
): Awaitable<void> {
    await (new EloquentCustomPivotCastTest())->run();
}
