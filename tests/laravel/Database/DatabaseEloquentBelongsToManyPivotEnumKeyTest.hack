namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

enum PivotEnumKeyRole: int as int {
    FOO = 5;
}

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyPivotEnumKeyTest.php.
 *
 * The models are the generated DbtOfUser and DbtOfRole fixtures. Pivot
 * writes take a keyset of the related key type; a Hack int-backed enum
 * declared "as int" is that type, so its cases go into the keyset
 * directly where Laravel unwraps a BackedEnum.
 */
final class DatabaseEloquentBelongsToManyPivotEnumKeyTest extends TestCase {
    private static async function roleNames(
        Connection $db,
        int $user,
    ): Awaitable<vec<string>> {
        $model = await Models\DbtOfUser::query($db)->findOrFail($user);
        return Vec\map(
            await $model->roles()->orderBy(#id)->get(),
            $role ==> $role->name,
        );
    }

    public async function testSyncAcceptsBackedEnumIds(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user =
            await Models\DbtOfUser::create(shape('email' => 'a@b.test'), $db);
        await Models\DbtOfRole::query($db)->insert(vec[
            shape('id' => 5, 'name' => 'editor'),
            shape('id' => 6, 'name' => 'viewer'),
        ]);

        $changes = await $user->roles()
            ->sync($db, keyset[PivotEnumKeyRole::FOO, 6]);

        self::assertSame(vec[5, 6], $changes['attached']);
        self::assertSame(
            vec['editor', 'viewer'],
            await self::roleNames($db, $user->id),
        );
    }

    public async function testToggleAcceptsBackedEnumIds(): Awaitable<void> {
        $db = await belongs_to_many_database();
        $user =
            await Models\DbtOfUser::create(shape('email' => 'a@b.test'), $db);
        await Models\DbtOfRole::query($db)
            ->insert(vec[shape('id' => 5, 'name' => 'editor')]);

        await $user->roles()->toggle($db, keyset[PivotEnumKeyRole::FOO]);
        self::assertSame(vec['editor'], await self::roleNames($db, $user->id));

        await $user->roles()->toggle($db, keyset[PivotEnumKeyRole::FOO]);
        self::assertSame(vec[], await self::roleNames($db, $user->id));
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_pivot_enum_key_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyPivotEnumKeyTest())->run();
}
