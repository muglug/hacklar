namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentPivotWithoutTimestampTest.php.
 *
 * The fixture's User, Role and role_user become the generated DbtPwt*
 * models over in-memory SQLite; role_user has a created_at column and no
 * updated_at, and the relation is withPivot('notes')->withTimestamps(
 * null, false), Laravel's withTimestamps(updatedAt: false).
 *
 * Hack-forced differences:
 * - There is no freezeSecond(), so created_at is checked to be the
 *   parent's fresh timestamp within the test's time window.
 * - The users come from create() rather than the auth user factory.
 */
final class EloquentPivotWithoutTimestampTest extends TestCase {
    public async function testAttachingModelWithoutTimestamps(
    ): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        foreach (
            vec[
                Sql::raw(
                    'CREATE TABLE dbt_pwt_users (id INTEGER PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_pwt_roles (id INTEGER PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_pwt_role_user (user_id INTEGER NOT NULL, role_id INTEGER NOT NULL, notes TEXT NOT NULL, created_at DATETIME NULL, PRIMARY KEY (user_id, role_id))',
                ),
            ] as $ddl
        ) {
            await $db->execute($ddl);
        }
        $before = (string)\gmdate('Y-m-d H:i:s');

        $user = await Models\DbtPwtUser::create($db, shape('name' => 'Taylor'));
        $role = await Models\DbtPwtRole::create($db, shape('name' => 'Admin'));

        await $user->roles()
            ->withPivot('notes')
            ->withTimestamps(null, false)
            ->attach($db, keyset[$role->id], dict['notes' => 'Laravel']);

        $row = await Models\DbtPwtRoleUser::query($db)
            ->where(#user_id, $user->id)
            ->where(#role_id, $role->id)
            ->where(#notes, 'Laravel')
            ->first();
        $createdAt = $row?->created_at;
        self::assertNotNull($createdAt);
        $after = (string)\gmdate('Y-m-d H:i:s');
        self::assertTrue(
            (string)$createdAt >= $before && (string)$createdAt <= $after,
            'created_at should be the attach time',
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_pivot_without_timestamp_test(
): Awaitable<void> {
    await (new EloquentPivotWithoutTimestampTest())->run();
}
