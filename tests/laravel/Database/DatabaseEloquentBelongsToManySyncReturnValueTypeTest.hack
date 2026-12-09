namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Keyset;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManySyncReturnValueTypeTest.php.
 *
 * The models are the generated DbtOfUser and string-keyed DbtSvArticle
 * fixtures over the dbt_sv_article_user pivot. Pivot writes take the
 * connection and a keyset of related ids, so the attached ids keep the
 * related key's type by construction; the test checks they stay strings,
 * including '1' and a number past PHP_INT_MAX. Pivot rows are read through
 * the generated pivot model, and the boolean flag is written as 1, since
 * pivot values are SQL scalars. The visible column shares its name with
 * Model::$visible, so it is read with getAttribute().
 */
final class DatabaseEloquentBelongsToManySyncReturnValueTypeTest
    extends TestCase {
    private static async function seedData(Connection $db): Awaitable<void> {
        await Models\DbtOfUser::create(
            $db,
            shape('id' => 1, 'email' => 'taylorotwell@gmail.com'),
        );
        await Models\DbtSvArticle::query($db)->insert(vec[
            shape(
                'id' => '7b7306ae-5a02-46fa-a84c-9538f45c7dd4',
                'title' => 'uuid title',
            ),
            shape('id' => '9223372036854775808', 'title' => 'Another title'),
            shape('id' => '1', 'title' => 'Another title'),
        ]);
    }

    private static async function visibility(
        Connection $db,
    ): Awaitable<vec<int>> {
        $rows = await Models\DbtSvArticleUser::query($db)
            ->where(#user_id, 1)
            ->get();
        $visible = vec[];
        foreach ($rows as $row)
            $visible[] = $row->getAttribute(#visible);
        return $visible;
    }

    public async function testSyncReturnValueType(): Awaitable<void> {
        $db = await belongs_to_many_database();
        await self::seedData($db);

        $user = await Models\DbtOfUser::query($db)->firstOrFail();
        $articleIDs = Keyset\map(
            await Models\DbtSvArticle::query($db)->get(),
            $article ==> $article->id,
        );

        $changes = await $user->articles()->sync($db, $articleIDs);

        // Strict comparison: the ids stay strings, never PHP-style ints.
        self::assertSame(vec($articleIDs), $changes['attached']);
        self::assertCount(3, await $user->articles()->get());
        self::assertSame(vec[0, 0, 0], await self::visibility($db));
    }

    public async function testSyncWithPivotDefaultsReturnValueType(
    ): Awaitable<void> {
        $db = await belongs_to_many_database();
        await self::seedData($db);

        $user = await Models\DbtOfUser::query($db)->firstOrFail();
        $articleIDs = Keyset\map(
            await Models\DbtSvArticle::query($db)->get(),
            $article ==> $article->id,
        );

        $changes = await $user->articles()
            ->syncWithPivotValues($db, $articleIDs, dict['visible' => 1]);

        self::assertSame(vec($articleIDs), $changes['attached']);
        self::assertSame(vec[1, 1, 1], await self::visibility($db));
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_sync_return_value_type_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManySyncReturnValueTypeTest())->run();
}
