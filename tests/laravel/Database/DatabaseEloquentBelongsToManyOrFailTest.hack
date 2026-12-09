namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyOrFailTest.php.
 *
 * The models are the generated DbtOfUser and DbtOfRole fixtures over the
 * dbt_of_role_user pivot. Pivot writes take the connection and a keyset
 * of related ids, and pivot attributes are raw values shared by every id.
 * The pivot rows are read through the generated pivot model. Pivot
 * values are SQL scalars, so the boolean flag is written as 1 or 0.
 */
final class DatabaseEloquentBelongsToManyOrFailTest extends TestCase {
    private static async function pivot(
        Connection $db,
        int $role,
    ): Awaitable<Models\DbtOfRoleUser> {
        return await Models\DbtOfRoleUser::query($db)
            ->where(#user_id, 1)
            ->where(#role_id, $role)
            ->firstOrFail();
    }

    public async function testSyncOrFail(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);

        $result = await $user->roles()->syncOrFail($db, keyset[1, 2]);

        self::assertEquals(vec[1, 2], $result['attached']);
        self::assertEmpty($result['detached']);
        self::assertEmpty($result['updated']);
        self::assertCount(2, await $user->roles()->get());
    }

    public async function testSyncWithoutDetachingOrFail(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);
        await $user->roles()->attach($db, keyset[1]);

        $result = await $user->roles()
            ->syncWithoutDetachingOrFail($db, keyset[2, 3]);

        self::assertEquals(vec[2, 3], $result['attached']);
        self::assertEmpty($result['detached']);
        self::assertCount(3, await $user->roles()->get());
    }

    public async function testAttachOrFail(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);

        await $user->roles()->attachOrFail($db, keyset[1]);

        self::assertCount(1, await $user->roles()->get());
    }

    public async function testAttachOrFailWithAttributes(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);

        await $user->roles()
            ->attachOrFail($db, keyset[1], dict['active' => 1]);

        self::assertSame(1, (await self::pivot($db, 1))->active);
    }

    public async function testDetachOrFail(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);
        await $user->roles()->attach($db, keyset[1, 2, 3]);

        $result = await $user->roles()->detachOrFail($db, keyset[1, 2]);

        self::assertSame(2, $result);
        self::assertCount(1, await $user->roles()->get());
    }

    public async function testDetachOrFailAll(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);
        await $user->roles()->attach($db, keyset[1, 2, 3]);

        $result = await $user->roles()->detachOrFail($db);

        self::assertSame(3, $result);
        self::assertCount(0, await $user->roles()->get());
    }

    public async function testToggleOrFail(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);
        await $user->roles()->attach($db, keyset[1]);

        $result = await $user->roles()->toggleOrFail($db, keyset[1, 2]);

        self::assertEquals(vec[1], $result['detached']);
        self::assertEquals(vec[2], $result['attached']);
        self::assertCount(1, await $user->roles()->get());
    }

    public async function testSyncWithPivotValuesOrFail(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);

        $result = await $user->roles()
            ->syncWithPivotValuesOrFail($db, keyset[1, 2], dict['active' => 1]);

        self::assertEquals(vec[1, 2], $result['attached']);
        self::assertEmpty($result['detached']);
        self::assertEmpty($result['updated']);
        self::assertSame(1, (await self::pivot($db, 1))->active);
    }

    public async function testUpdateExistingPivotOrFail(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user = await seed_belongs_to_many_roles($db);
        await $user->roles()->attach($db, keyset[1], dict['active' => 0]);

        $result = await $user->roles()
            ->updateExistingPivotOrFail($db, 1, dict['active' => 1]);

        self::assertSame(1, $result);
        self::assertSame(1, (await self::pivot($db, 1))->active);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_or_fail_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyOrFailTest())->run();
}
