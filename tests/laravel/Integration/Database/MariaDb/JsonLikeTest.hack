namespace Hacklar\Test\Laravel\Integration\Database\MariaDb;

use namespace App\Models;
use type Hacklar\Sql;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Schema\Blueprint;

/**
 * Port of laravel/framework tests/Integration/Database/MariaDb/JsonLikeTest.php.
 *
 * The tasks table is the generated DbtPlayer model (dbt_player), whose
 * json_col stands for upstream's data column, on a MariaDbConnection over
 * the suite's MySQL server (see MariaDbTestCase); the file runs in make
 * test-mysql. The typed query builder's LIKE takes a column label, not a
 * JSON path, so where('data->status', 'like', $pattern) is a raw where
 * over the connection grammar's wrap('json_col->status'), which is the
 * json_value() selector the upstream test checks. Nothing is left out.
 */
final class JsonLikeTest extends MariaDbTestCase {
    public async function testJsonLikeWithEmoji(): Awaitable<void> {
        $db = await self::db();
        await Models\DbtPlayer::query($db)->insert(vec[
            shape('json_col' => '{"status":"Building started 🔨"}'),
            shape('json_col' => '{"status":"Tests passed ✅"}'),
            shape('json_col' => '{"status":"Deployment complete 🌎"}'),
        ]);

        self::assertSame(
            1,
            await self::countLike($db, '%🔨%'),
            'Should find 1 record with hammer emoji',
        );
        self::assertSame(
            1,
            await self::countLike($db, '%Tests%'),
            'Should find 1 record with "Tests"',
        );
        self::assertSame(
            1,
            await self::countLike($db, '%🌎%'),
            'Should find 1 record with globe emoji',
        );
        self::assertSame(
            1,
            await self::countLike($db, '%complete%'),
            'Should find 1 record with "complete" before emoji',
        );
    }

    private static async function countLike(
        Connection $db,
        string $pattern,
    ): Awaitable<int> {
        return await Models\DbtPlayer::query($db)
            ->whereRaw(
                $db->getQueryGrammar()
                    ->wrap('json_col->status')
                    ->then(Sql::raw(' like '))
                    ->then(Sql::value($pattern)),
            )
            ->count();
    }

    private static async function db(): Awaitable<Connection> {
        $db = await static::mariadb();
        $schema = $db->getSchemaBuilder();
        await $schema->dropIfExists('dbt_player');
        await $schema->create('dbt_player', (Blueprint $table) ==> {
            $table->id();
            $table->json('json_col')->nullable();
            $table->float('float_col')->nullable();
        });
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_database_mariadb_json_like_test(
): Awaitable<void> {
    await (new JsonLikeTest())->run();
}
