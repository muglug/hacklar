namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyWherePivotClosureTest.php.
 *
 * The models are the generated DbtWpc* fixtures (projects, users and the
 * project_user pivot with muted and role). Laravel's wherePivot(Closure)
 * is wherePivotUsing(): the callback receives the pivot model and returns
 * its narrowed query, whose where clauses filter the pivot rows. The pivot
 * model's scopeActive() and scopeAdmins() are the active() and admins()
 * helpers here, applied to that query. Pivot writes take the connection and
 * a keyset of ids; muted is stored as 0 or 1.
 */
final class DatabaseEloquentBelongsToManyWherePivotClosureTest
    extends TestCase {
    private static async function db(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        foreach (
            vec[
                Sql::raw(
                    'CREATE TABLE dbt_wpc_projects (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_wpc_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_wpc_project_user (project_id INTEGER NOT NULL, user_id INTEGER NOT NULL, muted BOOLEAN NOT NULL DEFAULT 0, role VARCHAR(255) NULL, PRIMARY KEY (project_id, user_id))',
                ),
            ] as $ddl
        ) {
            await $db->execute($ddl);
        }
        return $db;
    }

    private static function active(
        Models\DbtWpcProjectUserQuery $query,
    ): Models\DbtWpcProjectUserQuery {
        return $query->where(#muted, 0);
    }

    private static function admins(
        Models\DbtWpcProjectUserQuery $query,
    ): Models\DbtWpcProjectUserQuery {
        return $query->where(#role, 'admin');
    }

    private static async function seed(
        vec<(string, int, ?string)> $users,
    ): Awaitable<(Connection, Models\DbtWpcProject, vec<int>)> {
        $db = await self::db();
        $project = await Models\DbtWpcProject::create(
            shape('title' => 'Project 1'),
            $db,
        );
        $ids = vec[];
        foreach ($users as list($name, $muted, $role)) {
            $user =
                await Models\DbtWpcUser::create(shape('name' => $name), $db);
            await $project->subscribers()->attach(
                $db,
                keyset[$user->id],
                dict['muted' => $muted, 'role' => $role],
            );
            $ids[] = $user->id;
        }
        return tuple($db, $project, $ids);
    }

    private static function ids(vec<Models\DbtWpcUser> $users): vec<int> {
        return Vec\sort(Vec\map($users, $user ==> $user->id));
    }

    public async function testWherePivotWithClosureCallsPivotModelScope(
    ): Awaitable<void> {
        list($_, $project, $ids) = await self::seed(vec[
            tuple('Active User', 0, 'admin'),
            tuple('Muted User', 1, 'member'),
        ]);

        $results = await $project->subscribers()
            ->wherePivotUsing($pivot ==> self::active($pivot->newQuery()))
            ->get();

        self::assertSame(vec[$ids[0]], self::ids($results));
    }

    public async function testOrWherePivotWithClosureCallsPivotModelScope(
    ): Awaitable<void> {
        list($_, $project, $ids) = await self::seed(vec[
            tuple('Admin', 1, 'admin'),
            tuple('Active', 0, 'member'),
            tuple('Muted Member', 1, 'member'),
        ]);

        $results = await $project->subscribers()
            ->wherePivot('role', \Hacklar\Comparison::EQ, 'admin')
            ->orWherePivotUsing($pivot ==> self::active($pivot->newQuery()))
            ->get();

        self::assertSame(vec[$ids[0], $ids[1]], self::ids($results));
    }

    public async function testWherePivotClosureWithMultipleScopeConditions(
    ): Awaitable<void> {
        list($_, $project, $ids) = await self::seed(vec[
            tuple('Active Admin', 0, 'admin'),
            tuple('Active Member', 0, 'member'),
            tuple('Muted Admin', 1, 'admin'),
        ]);

        $results = await $project->subscribers()
            ->wherePivotUsing(
                $pivot ==> self::admins(self::active($pivot->newQuery())),
            )
            ->get();

        self::assertSame(vec[$ids[0]], self::ids($results));
    }

    public async function testWherePivotClosureWithInlineWhere(
    ): Awaitable<void> {
        list($_, $project, $ids) = await self::seed(vec[
            tuple('User 1', 0, 'admin'),
            tuple('User 2', 0, 'member'),
        ]);

        $results = await $project->subscribers()
            ->wherePivotUsing(
                $pivot ==> $pivot->newQuery()->where(#role, 'admin'),
            )
            ->get();

        self::assertSame(vec[$ids[0]], self::ids($results));
    }

    public async function testWherePivotWithClosureScopesDetach(
    ): Awaitable<void> {
        list($db, $project, $ids) = await self::seed(vec[
            tuple('Active User', 0, null),
            tuple('Muted User', 1, null),
        ]);

        await $project->subscribers()
            ->wherePivotUsing($pivot ==> self::active($pivot->newQuery()))
            ->detach($db);

        self::assertSame(
            vec[$ids[1]],
            self::ids(await $project->subscribers()->get()),
        );
    }

    public async function testWherePivotWithClosureScopesSync(
    ): Awaitable<void> {
        list($db, $project, $ids) = await self::seed(vec[
            tuple('Active User', 0, null),
            tuple('Muted User', 1, null),
        ]);

        await $project->subscribers()
            ->wherePivotUsing($pivot ==> self::active($pivot->newQuery()))
            ->sync($db, keyset[]);

        $remaining = self::ids(await $project->subscribers()->get());
        self::assertTrue(C\contains($remaining, $ids[1]));
        self::assertFalse(C\contains($remaining, $ids[0]));
    }

    public async function testWherePivotWithClosureScopesUpdateExistingPivot(
    ): Awaitable<void> {
        list($db, $project, $ids) = await self::seed(vec[
            tuple('Active User', 0, 'member'),
            tuple('Muted User', 1, 'member'),
        ]);

        $affected = await $project->subscribers()
            ->wherePivotUsing($pivot ==> self::active($pivot->newQuery()))
            ->updateExistingPivot($db, $ids[1], dict['role' => 'admin']);

        self::assertSame(0, $affected);
        $pivot = await Models\DbtWpcProjectUser::query($db)
            ->where(#user_id, $ids[1])
            ->firstOrFail();
        self::assertSame('member', $pivot->role);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_where_pivot_closure_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyWherePivotClosureTest())->run();
}
