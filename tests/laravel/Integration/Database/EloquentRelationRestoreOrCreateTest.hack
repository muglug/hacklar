namespace Hacklar\Test\Laravel\Integration\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Integration/Database/EloquentRelationRestoreOrCreateTest.php.
 *
 * The models are the generated DbtRo* fixtures over in-memory SQLite:
 * countries reach posts and comments through users, users have many posts
 * and comments and belong to many roles. Posts, comments and roles soft
 * delete.
 *
 * Hack-forced differences:
 * - The relation methods take the related model's typed insert shape, so
 *   the has-many attributes carry user_id; the relation query still
 *   constrains it.
 * - The generated through relation needs non-null keys, so users'
 *   country_id and the children's user_id are NOT NULL DEFAULT 0.
 * - attach() takes the connection and a keyset of ids.
 */
final class EloquentRelationRestoreOrCreateTest extends TestCase {
    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        foreach (
            vec[
                Sql::raw(
                    'CREATE TABLE dbt_ro_countries (id INTEGER PRIMARY KEY AUTOINCREMENT)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_ro_users (id INTEGER PRIMARY KEY AUTOINCREMENT, country_id INTEGER NOT NULL DEFAULT 0)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_ro_posts (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL DEFAULT 0, title VARCHAR(255) NOT NULL, deleted_at DATETIME NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_ro_comments (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL DEFAULT 0, body VARCHAR(255) NOT NULL UNIQUE, deleted_at DATETIME NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_ro_roles (id INTEGER PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, deleted_at DATETIME NULL)',
                ),
                Sql::raw(
                    'CREATE TABLE dbt_ro_role_user (id INTEGER PRIMARY KEY AUTOINCREMENT, user_id INTEGER NOT NULL, role_id INTEGER NOT NULL)',
                ),
            ] as $ddl
        ) {
            await $db->execute($ddl);
        }
        return $db;
    }

    public async function testRestoreOrCreateOnHasMany(): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtRoUser::create(shape(), $db);
        $other = await Models\DbtRoUser::create(shape(), $db);

        $post = await $user->posts()->create(shape('title' => 'Draft'));
        await $post->delete();
        await (await $other->posts()->create(shape('title' => 'Draft')))
            ->delete();

        $restored = await $user->posts()
            ->restoreOrCreate(
                shape('user_id' => $user->id, 'title' => 'Draft'),
            );

        self::assertTrue($restored->is($post));
        self::assertFalse($restored->trashed());

        $created = await $user->posts()->restoreOrCreate(
            shape('user_id' => $user->id, 'title' => 'Published'),
        );

        self::assertSame($user->id, $created->user_id);
        self::assertSame(
            $user->id,
            await Models\DbtRoPost::query($db)
                ->where(#title, 'Published')
                ->value(#user_id),
        );
    }

    public async function testCreateOrRestoreOnHasMany(): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtRoUser::create(shape(), $db);

        $created = await $user->posts()
            ->createOrRestore(
                shape('user_id' => $user->id, 'title' => 'Draft'),
            );

        self::assertSame($user->id, $created->user_id);
        self::assertSame(
            $user->id,
            await Models\DbtRoPost::query($db)
                ->where(#title, 'Draft')
                ->value(#user_id),
        );
    }

    public async function testRestoreOrCreateOnHasManyThrough(
    ): Awaitable<void> {
        $db = await self::database();
        $country = await Models\DbtRoCountry::create(shape(), $db);
        $otherCountry = await Models\DbtRoCountry::create(shape(), $db);
        $otherUser = await Models\DbtRoUser::create(
            shape('country_id' => $otherCountry->id),
            $db,
        );
        $user = await Models\DbtRoUser::create(
            shape('country_id' => $country->id),
            $db,
        );

        await (await $otherUser->posts()->create(shape('title' => 'Other')))
            ->delete();
        await (await $otherUser->posts()->create(shape('title' => 'Other')))
            ->delete();
        $post = await $user->posts()->create(shape('title' => 'Draft'));
        await $post->delete();

        $restored = await $country->posts()
            ->restoreOrCreate(shape('title' => 'Draft'));

        self::assertTrue($restored->is($post));
        self::assertFalse((await $post->fresh())?->trashed() ?? true);
        self::assertSame(
            2,
            await Models\DbtRoPost::query($db)
                ->onlyTrashed()
                ->where(#title, 'Other')
                ->count(),
        );
    }

    public async function testCreateOrRestoreOnHasManyThrough(
    ): Awaitable<void> {
        $db = await self::database();
        $country = await Models\DbtRoCountry::create(shape(), $db);
        $otherCountry = await Models\DbtRoCountry::create(shape(), $db);
        $otherUser = await Models\DbtRoUser::create(
            shape('country_id' => $otherCountry->id),
            $db,
        );
        $user = await Models\DbtRoUser::create(
            shape('country_id' => $country->id),
            $db,
        );

        await (await $otherUser->comments()->create(shape('body' => 'First')))
            ->delete();
        await (await $otherUser->comments()->create(shape('body' => 'Second')))
            ->delete();
        $comment = await $user->comments()->create(shape('body' => 'Draft'));
        await $comment->delete();

        $restored = await $country->comments()
            ->createOrRestore(shape('body' => 'Draft'));

        self::assertTrue($restored->is($comment));
        self::assertFalse((await $comment->fresh())?->trashed() ?? true);
        self::assertSame(
            2,
            await Models\DbtRoComment::query($db)->onlyTrashed()->count(),
        );
    }

    public async function testRestoreOrCreateOnBelongsToMany(
    ): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtRoUser::create(shape(), $db);

        $other = await Models\DbtRoRole::create(shape('name' => 'other'), $db);
        await $other->delete();

        $editor =
            await Models\DbtRoRole::create(shape('name' => 'editor'), $db);
        await $user->roles()->attach($db, keyset[$editor->id]);
        await $editor->delete();

        $restored = await $user->roles()
            ->restoreOrCreate(shape('name' => 'editor'));

        self::assertTrue($restored->is($editor));
        self::assertFalse((await $editor->fresh())?->trashed() ?? true);
        self::assertTrue((await $other->fresh())?->trashed() ?? false);

        $created = await $user->roles()
            ->restoreOrCreate(shape('name' => 'admin'));

        self::assertTrue(
            await $user->roles()->whereKey($created->id)->exists(),
        );
    }

    public async function testRestoreOrCreateOnBelongsToManyRestoresUnattachedModel(
    ): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtRoUser::create(shape(), $db);

        $role = await Models\DbtRoRole::create(shape('name' => 'admin'), $db);
        await $role->delete();

        $restored = await $user->roles()
            ->restoreOrCreate(shape('name' => 'admin'));

        self::assertTrue($restored->is($role));
        self::assertFalse((await $role->fresh())?->trashed() ?? true);
        self::assertSame(
            1,
            await Models\DbtRoRole::query($db)->withTrashed()->count(),
        );
        self::assertTrue(await $user->roles()->whereKey($role->id)->exists());
    }

    public async function testCreateOrRestoreOnBelongsToMany(
    ): Awaitable<void> {
        $db = await self::database();
        $user = await Models\DbtRoUser::create(shape(), $db);

        $created = await $user->roles()
            ->createOrRestore(shape('name' => 'admin'));

        self::assertTrue(
            await $user->roles()->whereKey($created->id)->exists(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_eloquent_relation_restore_or_create_test(
): Awaitable<void> {
    await (new EloquentRelationRestoreOrCreateTest())->run();
}
