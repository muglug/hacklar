namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManySyncTouchesParentTest.php.
 *
 * The models are the generated DbtStp* fixtures. The article's users
 * relation sets the generator's "using" option, Laravel's using(), so
 * sync() deletes detached pivot models, and the pivot model touches its
 * article. Carbon::setTestNow() has no counterpart for the generated
 * models, so the rows start with an old updated_at and the test checks
 * which of them sync() moved.
 */
final class DatabaseEloquentBelongsToManySyncTouchesParentTest
    extends TestCase {
    const string OLD = '2021-07-19 10:13:14';

    public async function testSyncWithDetachedValuesShouldTouch(
    ): Awaitable<void> {
        $db = await self::seed();
        $article = await Models\DbtStpArticle::query($db)->findOrFail('1');
        await $article->users()->sync($db, keyset['1', '2', '3']);
        await $db->execute(Sql::raw(
            'UPDATE dbt_stp_articles SET updated_at = \'2021-07-19 10:13:14\'',
        ));

        $result = await $article->users()->sync($db, keyset['1', '2']);

        self::assertCount(1, $result['detached']);
        self::assertSame('3', (string)$result['detached'][0]);
        $article = await $article->refresh();
        self::assertNotSame(self::OLD, $article->updated_at);
        foreach (vec['1', '2', '3'] as $id) {
            self::assertSame(
                self::OLD,
                (await Models\DbtStpUser::query($db)->findOrFail($id))
                    ->updated_at,
            );
        }
    }

    private static async function seed(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_stp_articles (id VARCHAR(36) NOT NULL PRIMARY KEY, title VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_stp_users (id VARCHAR(36) NOT NULL PRIMARY KEY, email VARCHAR(255) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_stp_article_user (article_id VARCHAR(36) NOT NULL, user_id VARCHAR(36) NOT NULL, created_at DATETIME NULL, updated_at DATETIME NULL, PRIMARY KEY (article_id, user_id))',
        ));
        await $db->execute(Sql::raw(
            'INSERT INTO dbt_stp_users (id, email, created_at, updated_at) VALUES (\'1\', \'a@laravel.com\', \'2021-07-19 10:13:14\', \'2021-07-19 10:13:14\'), (\'2\', \'b@laravel.com\', \'2021-07-19 10:13:14\', \'2021-07-19 10:13:14\'), (\'3\', \'c@laravel.com\', \'2021-07-19 10:13:14\', \'2021-07-19 10:13:14\')',
        ));
        await Models\DbtStpArticle::create(
            shape('id' => '1', 'title' => 'uuid title'),
            $db,
        );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_sync_touches_parent_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManySyncTouchesParentTest())->run();
}
