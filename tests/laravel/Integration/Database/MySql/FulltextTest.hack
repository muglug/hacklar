namespace Hacklar\Test\Laravel\Integration\Database\MySql;

use namespace App\Models;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MySql/FulltextTest.php.
 *
 * The articles table is the generated DbtFtArticle model (dbt_ft_articles)
 * on the MySQL test connection; the file runs in make test-mysql. Laravel's
 * whereFullText options array is a FullTextOptions shape, and the columns
 * are the generated field members. Nothing is left out.
 */
final class FulltextTest extends TestCase {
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
        self::assertSame('MySQL Tutorial', $articles[0]->title);
        self::assertSame('MySQL vs. YourSQL', $articles[1]->title);
    }

    public async function testWhereFulltextWithBooleanMode(): Awaitable<void> {
        $db = await self::db();
        $articles = await Models\DbtFtArticle::query($db)
            ->whereFullText(
                vec[
                    Models\DbtFtArticleFields::title,
                    Models\DbtFtArticleFields::body,
                ],
                '+MySQL -YourSQL',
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
        $db = await \App\connect();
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
                'title' => 'MySQL Tutorial',
                'body' => 'DBMS stands for DataBase ...',
            ),
            shape(
                'title' => 'How To Use MySQL Well',
                'body' => 'After you went through a ...',
            ),
            shape(
                'title' => 'Optimizing MySQL',
                'body' => 'In this tutorial, we show ...',
            ),
            shape(
                'title' => '1001 MySQL Tricks',
                'body' => '1. Never run mysqld as root. 2. ...',
            ),
            shape(
                'title' => 'MySQL vs. YourSQL',
                'body' => 'In the following database comparison ...',
            ),
            shape(
                'title' => 'MySQL Security',
                'body' => 'When configured properly, MySQL ...',
            ),
        ]);
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mysql_fulltext_test(
): Awaitable<void> {
    await (new FulltextTest())->run();
}
