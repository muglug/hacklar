namespace Hacklar\Test\Laravel\Integration\Database\MariaDb;

use namespace App\Models;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MariaDb/FulltextTest.php.
 *
 * The articles table is the generated DbtFtArticle model (dbt_ft_articles)
 * on a MariaDbConnection over the suite's MySQL server (see
 * MariaDbTestCase); the file runs in make test-mysql. Laravel's
 * whereFullText options array is a FullTextOptions shape, and the columns
 * are the generated field members. Nothing is left out.
 */
final class FulltextTest extends MariaDbTestCase {
    public async function testWhereFulltext(): Awaitable<void> {
        $db = await self::db();
        $articles = await Models\DbtFtArticle::query($db)
            ->whereFullText(
                vec[
                    Models\DbtFtArticleFields::title,
                    Models\DbtFtArticleFields::body,
                ],
                'database',
            )
            ->get();

        self::assertCount(2, $articles);
        self::assertSame('MariaDB Tutorial', $articles[0]->title);
        self::assertSame('MariaDB vs. YourSQL', $articles[1]->title);
    }

    public async function testWhereFulltextWithBooleanMode(): Awaitable<void> {
        $db = await self::db();
        $articles = await Models\DbtFtArticle::query($db)
            ->whereFullText(
                vec[
                    Models\DbtFtArticleFields::title,
                    Models\DbtFtArticleFields::body,
                ],
                '+MariaDB -YourSQL',
                shape('mode' => 'boolean'),
            )
            ->get();

        self::assertCount(5, $articles);
    }

    public async function testWhereFulltextWithExpandedQuery(
    ): Awaitable<void> {
        $db = await self::db();
        $articles = await Models\DbtFtArticle::query($db)
            ->whereFullText(
                vec[
                    Models\DbtFtArticleFields::title,
                    Models\DbtFtArticleFields::body,
                ],
                'database',
                shape('expanded' => true),
            )
            ->get();

        self::assertCount(6, $articles);
    }

    private static async function db(): Awaitable<Connection> {
        $db = await static::mariadb();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_ft_articles');
        await $schema->create('dbt_ft_articles', (Blueprint $table) ==> {
            $table->id('id');
            $table->string('title', 200);
            $table->text('body');
            $table->fullText(vec['title', 'body']);
        });
        await Models\DbtFtArticle::query($db)->insert(vec[
            shape(
                'title' => 'MariaDB Tutorial',
                'body' => 'DBMS stands for DataBase ...',
            ),
            shape(
                'title' => 'How To Use MariaDB Well',
                'body' => 'After you went through a ...',
            ),
            shape(
                'title' => 'Optimizing MariaDB',
                'body' => 'In this tutorial, we show ...',
            ),
            shape(
                'title' => '1001 MariaDB Tricks',
                'body' => '1. Never run mariadbd as root. 2. ...',
            ),
            shape(
                'title' => 'MariaDB vs. YourSQL',
                'body' => 'In the following database comparison ...',
            ),
            shape(
                'title' => 'MariaDB Security',
                'body' => 'When configured properly, MariaDB ...',
            ),
        ]);
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mariadb_fulltext_test(
): Awaitable<void> {
    await (new FulltextTest())->run();
}
