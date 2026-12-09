namespace Hacklar\Test\Laravel\Integration\Database\MySql;

use namespace App\Models;
use namespace HH\Lib\Str;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Query\Expression;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MySql/JoinLateralTest.php.
 *
 * The users and posts tables are the generated DbtJlUser and DbtJlPost
 * models on the MySQL test connection; the file runs in make test-mysql.
 *
 * Hack-forced differences:
 * - select('title as best_post_title') becomes selectExpression() with
 *   an alias, and whereColumn('user_id', 'users.id') a raw comparison of
 *   the two qualified columns, since the outer table's columns are not
 *   labels of the subquery's table.
 * - The outer query selects its id and the lateral columns explicitly;
 *   the rows are read through the models' attributes.
 */
final class JoinLateralTest extends TestCase {
    public async function testJoinLateral(): Awaitable<void> {
        $db = await self::db();
        if ($db is null) return;

        $userWithPosts = await self::users($db, 1)
            ->joinLateral(self::subquery($db), 'best_post')
            ->get();
        self::assertCount(2, $userWithPosts);
        self::assertEquals(
            7,
            $userWithPosts[0]->getAttributes()['best_post_rating'] ?? null,
        );
        self::assertEquals(
            3,
            $userWithPosts[1]->getAttributes()['best_post_rating'] ?? null,
        );

        $userWithoutPosts = await self::users($db, 2)
            ->joinLateral(self::subquery($db), 'best_post')
            ->get();
        self::assertCount(0, $userWithoutPosts);
    }

    public async function testLeftJoinLateral(): Awaitable<void> {
        $db = await self::db();
        if ($db is null) return;

        $userWithPosts = await self::users($db, 1)
            ->leftJoinLateral(self::subquery($db), 'best_post')
            ->get();
        self::assertCount(2, $userWithPosts);
        self::assertEquals(
            7,
            $userWithPosts[0]->getAttributes()['best_post_rating'] ?? null,
        );
        self::assertEquals(
            3,
            $userWithPosts[1]->getAttributes()['best_post_rating'] ?? null,
        );

        $userWithoutPosts = await self::users($db, 2)
            ->leftJoinLateral(self::subquery($db), 'best_post')
            ->get();
        self::assertCount(1, $userWithoutPosts);
        $attributes = $userWithoutPosts[0]->getAttributes();
        self::assertTrue(self::hasNull($attributes, 'best_post_title'));
        self::assertTrue(self::hasNull($attributes, 'best_post_rating'));
    }

    private static function hasNull(
        dict<string, \HackCompat\Scalar> $row,
        string $key,
    ): bool {
        return \HH\Lib\C\contains_key($row, $key) && $row[$key] is null;
    }

    private static function subquery(Connection $db): Models\DbtJlPostQuery {
        return Models\DbtJlPost::query($db)
            ->selectExpression(
                new Expression(Sql::identifier('title')),
                'best_post_title',
            )
            ->selectExpression(
                new Expression(Sql::identifier('rating')),
                'best_post_rating',
            )
            ->whereRaw(
                Sql::column('dbt_jl_posts', 'user_id')
                    ->then(Sql::raw(' = '))
                    ->then(Sql::column('dbt_jl_users', 'id')),
            )
            ->orderBy(#rating, \Hacklar\Direction::DESC)
            ->limit(2);
    }

    private static function users(
        Connection $db,
        int $id,
    ): Models\DbtJlUserQuery {
        return Models\DbtJlUser::query($db)
            ->select(#id)
            ->selectRaw(Sql::column('best_post', 'best_post_title'))
            ->selectRaw(Sql::column('best_post', 'best_post_rating'))
            ->where(#id, $id);
    }

    // The seeded MySQL connection, or null where lateral joins are not
    // supported, as the upstream checkMySqlVersion() skips.
    private static async function db(): Awaitable<?Connection> {
        $db = await \App\connect();
        $version = (string)(await $db->scalar(Sql::raw('select version()')));
        if (
            Str\contains($version, 'Maria') ||
            \version_compare($version, '8.0.14', '<')
        ) return null;
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_jl_posts');
        await $schema->dropIfExists('dbt_jl_users');
        await $schema->create('dbt_jl_users', (Blueprint $table) ==> {
            $table->id('id');
            $table->string('name');
        });
        await $schema->create('dbt_jl_posts', (Blueprint $table) ==> {
            $table->id('id');
            $table->string('title');
            $table->integer('rating');
            $table->unsignedBigInteger('user_id');
        });
        await Models\DbtJlUser::query($db)->insert(vec[
            shape('name' => Str\repeat('a', 16)),
            shape('name' => Str\repeat('b', 16)),
        ]);
        await Models\DbtJlPost::query($db)->insert(vec[
            shape('title' => 'one', 'rating' => 1, 'user_id' => 1),
            shape('title' => 'three', 'rating' => 3, 'user_id' => 1),
            shape('title' => 'seven', 'rating' => 7, 'user_id' => 1),
        ]);
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mysql_join_lateral_test(
): Awaitable<void> {
    await (new JoinLateralTest())->run();
}
