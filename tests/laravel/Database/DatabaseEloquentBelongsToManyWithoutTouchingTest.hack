namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Model;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyWithoutTouchingTest.php.
 *
 * The models are the generated DbtWtUser and DbtWtArticle fixtures
 * (articles keep only updated_at) over a real in-memory SQLite database
 * instead of a mocked relation.
 */
final class DatabaseEloquentBelongsToManyWithoutTouchingTest extends TestCase {
    public async function testItWillNotTouchRelatedModelsWhenUpdatingChild(
    ): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(
            Sql::raw('CREATE TABLE dbt_wt_users (id INTEGER PRIMARY KEY)'),
        );
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_wt_articles (id INTEGER PRIMARY KEY, title TEXT, updated_at TEXT)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_wt_article_user (user_id INTEGER, article_id INTEGER, PRIMARY KEY (user_id, article_id))',
        ));
        await $db->execute(Sql::raw('INSERT INTO dbt_wt_users VALUES (1)'));
        await $db->execute(
            Sql::raw("INSERT INTO dbt_wt_articles VALUES (1, 'title', null)"),
        );
        await $db->execute(
            Sql::raw('INSERT INTO dbt_wt_article_user VALUES (1, 1)'),
        );

        $user = await Models\DbtWtUser::query($db)->findOrFail(1);
        $relation = $user->articles();

        self::assertFalse(Models\DbtWtArticle::isIgnoringTouch());

        await Model::withoutTouching(async () ==> {
            self::assertTrue(Models\DbtWtArticle::isIgnoringTouch());
            await $relation->touch();
        });

        self::assertNull(
            (await Models\DbtWtArticle::query($db)->findOrFail(1))->updated_at,
        );

        await $relation->touch();

        self::assertNotNull(
            (await Models\DbtWtArticle::query($db)->findOrFail(1))->updated_at,
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_without_touching_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyWithoutTouchingTest())->run();
}
