namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyLazyByIdTest.php.
 *
 * The users, articles and article_user tables become the fixtures
 * DbtBmUser, DbtBmLazyArticle and DbtBmLazyArticleUser over an in-memory SQLite
 * database.
 *
 * Hack-forced differences:
 * - sync() takes the connection and a keyset of ids.
 * - lazyById() returns an async generator, iterated with foreach await in
 *   place of LazyCollection::each(); the counter needs no Ref there.
 */
final class DatabaseEloquentBelongsToManyLazyByIdTest extends TestCase {
    public async function testBelongsToLazyById(): Awaitable<void> {
        $user = await self::seedData();
        $i = 0;

        foreach ($user->lazyArticles()->lazyById(1) await as $model) {
            $i++;
            self::assertEquals($i, $model->aid);
        }

        self::assertSame(3, $i);
    }

    private static async function seedData(): Awaitable<Models\DbtBmUser> {
        $db = await integration_database();
        await Models\DbtBmUser::query($db)->create(
            shape('id' => 1, 'email' => 'taylorotwell@gmail.com'),
        );
        await Models\DbtBmLazyArticle::query($db)->insert(vec[
            shape('aid' => 1, 'title' => 'Another title'),
            shape('aid' => 2, 'title' => 'Another title'),
            shape('aid' => 3, 'title' => 'Another title'),
        ]);

        $user = await Models\DbtBmUser::query($db)->firstOrFail();
        await $user->lazyArticles()->sync($db, keyset[3, 1, 2]);
        return $user;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_lazy_by_id_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyLazyByIdTest())->run();
}
