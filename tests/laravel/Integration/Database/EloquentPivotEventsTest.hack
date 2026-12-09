namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\{Comparison, Sql};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentPivotEventsTest.php.
 *
 * The models are the generated DbtPe* fixtures. The collaborators relation
 * sets the generator's "using" option, Laravel's using(): attach, detach,
 * sync and updateExistingPivot then save and delete DbtPeProjectUser
 * pivot models, so their events fire. The managers and contributors
 * relations are the collaborators relation with withPivotValue() and
 * wherePivot(), as upstream declares them. The listeners are registered
 * once on the generated pivot model; $_SERVER becomes static properties.
 * Pivot attributes are raw values, so permissions are JSON strings.
 *
 * sync() takes no per-id attributes, so upstream's sync with attributes
 * becomes attach() plus updateExistingPivot() in the first case and is
 * left out of the managers case.
 *
 * Left out:
 * - testCustomMorphPivotClassDetachAttributes,
 *   testCustomMorphPivotWithoutPrimaryKeyTouchesOwnersOnDetach: the
 *   morph pivots read morphClass and morphType from the pivot instance and
 *   touch owners through a pivot without a key, which the generated morph
 *   pivots do not model.
 */
final class EloquentPivotEventsTest extends TestCase {
    public static vec<string> $eventsCalled = vec[];
    public static dict<string, \HackCompat\Scalar> $updatedAttributes = dict[];
    public static dict<string, \HackCompat\Scalar> $updatedDirty = dict[];
    private static bool $registered = false;

    private static async function seed(): Awaitable<
        (Connection, Models\DbtPeUser, Models\DbtPeUser, Models\DbtPeProject),
    > {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_pe_users (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, email VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_pe_projects (id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_pe_project_users (user_id INTEGER NOT NULL, project_id INTEGER NOT NULL, permissions TEXT NULL, role VARCHAR(255) NULL, PRIMARY KEY (project_id, user_id))',
        ));
        if (!self::$registered) {
            self::$registered = true;
            foreach (
                vec[
                    'creating',
                    'created',
                    'updating',
                    'saving',
                    'saved',
                    'deleting',
                    'deleted',
                ] as $event
            ) {
                $listener = (Models\DbtPeProjectUser $_) ==> {
                    self::$eventsCalled[] = $event;
                    return null;
                };
                switch ($event) {
                    case 'creating':
                        Models\DbtPeProjectUser::creating($listener);
                        break;
                    case 'created':
                        Models\DbtPeProjectUser::created($listener);
                        break;
                    case 'updating':
                        Models\DbtPeProjectUser::updating($listener);
                        break;
                    case 'saving':
                        Models\DbtPeProjectUser::saving($listener);
                        break;
                    case 'saved':
                        Models\DbtPeProjectUser::saved($listener);
                        break;
                    case 'deleting':
                        Models\DbtPeProjectUser::deleting($listener);
                        break;
                    default:
                        Models\DbtPeProjectUser::deleted($listener);
                }
            }
            Models\DbtPeProjectUser::updated(($pivot) ==> {
                self::$updatedAttributes = $pivot->getAttributes();
                self::$updatedDirty = $pivot->getDirty();
                self::$eventsCalled[] = 'updated';
                return null;
            });
        }
        self::$eventsCalled = vec[];
        $user = await Models\DbtPeUser::create(
            shape('email' => 'taylor@laravel.com'),
            $db,
        );
        $user2 = await Models\DbtPeUser::create(
            shape('email' => 'ralph@ralphschindler.com'),
            $db,
        );
        $project = await Models\DbtPeProject::create(
            shape('name' => 'Test Project'),
            $db,
        );
        return tuple($db, $user, $user2, $project);
    }

    public async function testPivotWillTriggerEventsToBeFired(
    ): Awaitable<void> {
        list($db, $user, $user2, $project) = await self::seed();

        await $project->collaborators()->attach($db, keyset[$user->id]);
        self::assertEquals(
            vec['saving', 'creating', 'created', 'saved'],
            self::$eventsCalled,
        );

        self::$eventsCalled = vec[];
        await $project->collaborators()->sync($db, keyset[$user2->id]);
        self::assertEquals(
            vec[
                'deleting',
                'deleted',
                'saving',
                'creating',
                'created',
                'saved',
            ],
            self::$eventsCalled,
        );

        self::$eventsCalled = vec[];
        // sync([$user->id => ['role' => 'owner'], $user2->id => [...]]):
        // per-id attributes become an attach and an update.
        await $project->collaborators()
            ->attach($db, keyset[$user->id], dict['role' => 'owner']);
        await $project->collaborators()->updateExistingPivot(
            $db,
            $user2->id,
            dict['role' => 'contributor'],
        );
        self::assertEquals(
            vec[
                'saving',
                'creating',
                'created',
                'saved',
                'saving',
                'updating',
                'updated',
                'saved',
            ],
            self::$eventsCalled,
        );

        self::$eventsCalled = vec[];
        await $project->collaborators()->detach($db, keyset[$user->id]);
        self::assertEquals(vec['deleting', 'deleted'], self::$eventsCalled);
    }

    public async function testPivotWithPivotValueWillTriggerEventsToBeFired(
    ): Awaitable<void> {
        list($db, $user, $user2, $project) = await self::seed();
        $managers = () ==>
            $project->collaborators()->withPivotValue('role', 'manager');

        await $managers()->attach($db, keyset[$user->id]);
        self::assertEquals(
            vec['saving', 'creating', 'created', 'saved'],
            self::$eventsCalled,
        );
        await $managers()->attach($db, keyset[$user2->id]);

        self::$eventsCalled = vec[];
        await $managers()->updateExistingPivot(
            $db,
            $user->id,
            dict['permissions' => '["foo","bar"]'],
        );
        self::assertEquals(
            vec['saving', 'updating', 'updated', 'saved'],
            self::$eventsCalled,
        );

        await $managers()->detach($db, keyset[$user2->id]);
        self::$eventsCalled = vec[];
        await $managers()->sync($db, keyset[$user2->id]);
        self::assertEquals(
            vec[
                'deleting',
                'deleted',
                'saving',
                'creating',
                'created',
                'saved',
            ],
            self::$eventsCalled,
        );

        self::$eventsCalled = vec[];
        await $managers()->detach($db, keyset[$user2->id]);
        self::assertEquals(vec['deleting', 'deleted'], self::$eventsCalled);
    }

    public async function testPivotWithPivotCriteriaTriggerEventsToBeFiredOnCreateUpdateNoneOnDetach(
    ): Awaitable<void> {
        list($db, $user, $user2, $project) = await self::seed();
        $contributors = () ==> $project->collaborators()
            ->wherePivot('role', Comparison::EQ, 'contributor');

        await $contributors()->sync($db, keyset[$user->id, $user2->id]);
        self::assertEquals(
            vec[
                'saving',
                'creating',
                'created',
                'saved',
                'saving',
                'creating',
                'created',
                'saved',
            ],
            self::$eventsCalled,
        );

        self::$eventsCalled = vec[];
        await $contributors()->detach($db, keyset[$user->id]);
        self::assertSame(vec[], self::$eventsCalled);
    }

    public async function testCustomPivotUpdateEventHasExistingAttributes(
    ): Awaitable<void> {
        list($db, $user, $_, $project) = await self::seed();
        await $project->collaborators()->attach(
            $db,
            keyset[$user->id],
            dict['permissions' => '["foo","bar"]'],
        );

        await $project->collaborators()->updateExistingPivot(
            $db,
            $user->id,
            dict['role' => 'Lead Developer'],
        );

        self::assertEquals(
            dict[
                'user_id' => 1,
                'project_id' => 1,
                'permissions' => '["foo","bar"]',
                'role' => 'Lead Developer',
            ],
            self::$updatedAttributes,
        );
    }

    public async function testCustomPivotUpdateEventHasDirtyCorrect(
    ): Awaitable<void> {
        list($db, $user, $_, $project) = await self::seed();
        await $project->collaborators()->attach(
            $db,
            keyset[$user->id],
            dict['permissions' => '["foo","bar"]', 'role' => 'Developer'],
        );

        await $project->collaborators()->updateExistingPivot(
            $db,
            $user->id,
            dict['role' => 'Lead Developer'],
        );

        self::assertSame(dict['role' => 'Lead Developer'], self::$updatedDirty);
    }
}

<<__EntryPoint>>
async function laravel_integration_eloquent_pivot_events_test(
): Awaitable<void> {
    await (new EloquentPivotEventsTest())->run();
}
