namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use function Hacklar\Test\Laravel\Integration\Database\integration_database;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyChunkByIdTest.php.
 *
 * The users, articles and article_user tables become the fixtures
 * DbtBmUser, DbtBmArticle and DbtBmArticleUser over an in-memory SQLite
 * database.
 *
 * Hack-forced differences:
 * - The counter captured by reference is a Ref, as Hack lambdas capture
 *   by value.
 * - sync() takes the connection and a keyset of ids.
 * - The chunk is a vec of models, where Laravel passes a Collection.
 */
final class DatabaseEloquentBelongsToManyChunkByIdTest extends TestCase {
    public async function testBelongsToChunkById(): Awaitable<void> {
        $user = await self::seedData();
        $i = new Ref(0);

        await $user->articles()->chunkById(1, async ($collection, $_) ==> {
            $i->value++;
            self::assertEquals($i->value, $collection[0]->id);
            return null;
        });

        self::assertSame(3, $i->value);
    }

    public async function testBelongsToChunkByIdDesc(): Awaitable<void> {
        $user = await self::seedData();
        $i = new Ref(0);

        await $user->articles()
            ->chunkByIdDesc(1, async ($collection, $_) ==> {
                self::assertEquals(3 - $i->value, $collection[0]->id);
                $i->value++;
                return null;
            });

        self::assertSame(3, $i->value);
    }

    private static async function seedData(): Awaitable<Models\DbtBmUser> {
        $db = await integration_database();
        await Models\DbtBmUser::query($db)->create(
            shape('id' => 1, 'email' => 'taylorotwell@gmail.com'),
        );
        await Models\DbtBmArticle::query($db)->insert(vec[
            shape('id' => 1, 'title' => 'Another title'),
            shape('id' => 2, 'title' => 'Another title'),
            shape('id' => 3, 'title' => 'Another title'),
        ]);

        $user = await Models\DbtBmUser::query($db)->firstOrFail();
        await $user->articles()->sync($db, keyset[3, 1, 2]);
        return $user;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_chunk_by_id_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyChunkByIdTest())->run();
}
