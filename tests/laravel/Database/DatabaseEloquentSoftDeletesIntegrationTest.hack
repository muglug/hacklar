namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of parts of laravel/framework
 * tests/Database/DatabaseEloquentSoftDeletesIntegrationTest.php: the static
 * scopes and restoreOrCreate()/createOrRestore().
 *
 * Hack-forced differences:
 * - The users become the fixture EleSoftPrunable over an in-memory SQLite
 *   database, with Model's connection resolver pointed at it.
 * - restoreOrCreate() and createOrRestore() take the model's typed insert
 *   shape and are bound to restorable models; Laravel adds them to the
 *   builder as macros. createOrRestore() finds the existing row through
 *   createOrFirst()'s unique-key conflict, here the primary key.
 *
 * Left out:
 * - The rest of the file: soft deletion and its relation cases are covered
 *   by tests/model_soft_deletes.hack.
 */
final class DatabaseEloquentSoftDeletesIntegrationTest extends TestCase {
    public async function testStaticScopes(): Awaitable<void> {
        await self::seed();
        self::assertSame(
            2,
            await Models\EleSoftPrunable::withTrashed()->count(),
        );
        self::assertSame(
            1,
            await Models\EleSoftPrunable::withoutTrashed()->count(),
        );
        self::assertSame(
            1,
            await Models\EleSoftPrunable::onlyTrashed()->count(),
        );
        self::assertSame(
            1,
            await Models\EleSoftPrunable::withTrashed(false)->count(),
        );
        self::assertCount(1, await Models\EleSoftPrunable::all());
    }

    public async function testRestoreOrCreateRestoresATrashedRecordOrCreatesANewOne(
    ): Awaitable<void> {
        await self::seed();

        $restored = await Models\EleSoftPrunable::restoreOrCreate(
            shape('id' => 1, 'name' => 'taylor'),
        );
        self::assertSame(1, $restored->id);
        self::assertFalse($restored->trashed());
        self::assertSame(2, C\count(await Models\EleSoftPrunable::all()));

        $created = await Models\EleSoftPrunable::restoreOrCreate(
            shape('id' => 3, 'name' => 'foo'),
            shape('name' => 'foo'),
        );
        self::assertTrue($created->wasRecentlyCreated);
        self::assertSame(3, C\count(await Models\EleSoftPrunable::all()));
    }

    public async function testCreateOrRestoreRestoresATrashedRecordOrCreatesANewOne(
    ): Awaitable<void> {
        await self::seed();

        $restored = await Models\EleSoftPrunable::createOrRestore(
            shape('id' => 1, 'name' => 'taylor'),
        );
        self::assertSame(1, $restored->id);
        self::assertFalse($restored->trashed());
        self::assertSame(2, C\count(await Models\EleSoftPrunable::all()));

        $created = await Models\EleSoftPrunable::createOrRestore(
            shape('id' => 3, 'name' => 'foo'),
        );
        self::assertTrue($created->wasRecentlyCreated);
        self::assertSame(3, C\count(await Models\EleSoftPrunable::all()));
    }

    private static async function seed(): Awaitable<void> {
        $db = await eloquent_database();
        await Models\EleSoftPrunable::create(
            $db,
            shape('id' => 1, 'name' => 'taylor'),
        );
        await Models\EleSoftPrunable::create(
            $db,
            shape('id' => 2, 'name' => 'abigail'),
        );
        $trashed = await Models\EleSoftPrunable::query($db)->findOrFail(1);
        await $trashed->delete();
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_soft_deletes_integration_test(
): Awaitable<void> {
    await (new DatabaseEloquentSoftDeletesIntegrationTest())->run();
}
