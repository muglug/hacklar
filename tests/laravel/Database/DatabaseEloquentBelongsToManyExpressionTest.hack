namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\C;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Database\Query\Expression;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyExpressionTest.php.
 *
 * The models are the generated DbtExPost and DbtExTag fixtures, with posts
 * morphed to many tags through dbt_ex_taggables. Pivot writes take the
 * connection and a keyset of ids with attributes shared by every id, so
 * the per-id sync records become one attach per type. An Expression wraps
 * checked Sql, built here from literals.
 */
final class DatabaseEloquentBelongsToManyExpressionTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Model::clearBootedModels();
    }

    private static async function seedData(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_ex_posts (id INTEGER PRIMARY KEY AUTOINCREMENT)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_ex_tags (id INTEGER PRIMARY KEY AUTOINCREMENT)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_ex_taggables (tag_id INTEGER NOT NULL, taggable_id INTEGER NOT NULL, type VARCHAR(10) NOT NULL, taggable_type VARCHAR(255) NOT NULL, PRIMARY KEY (tag_id, taggable_id, taggable_type))',
        ));
        $p1 = await Models\DbtExPost::query($db)->create(shape());
        $p2 = await Models\DbtExPost::query($db)->create(shape());
        $t1 = await Models\DbtExTag::query($db)->create(shape());
        $t2 = await Models\DbtExTag::query($db)->create(shape());
        $t3 = await Models\DbtExTag::query($db)->create(shape());

        await $p1->tags()->attach($db, keyset[$t1->id], dict['type' => 't1']);
        await $p1->tags()->attach($db, keyset[$t2->id], dict['type' => 't2']);
        await $p2->tags()->attach($db, keyset[$t2->id], dict['type' => 't2']);
        await $p2->tags()->attach($db, keyset[$t3->id], dict['type' => 't3']);
        return $db;
    }

    public async function testAmbiguousColumnsExpression(): Awaitable<void> {
        $db = await self::seedData();

        $tags = await (await Models\DbtExPost::query($db)->findOrFail(1))
            ->tags()
            ->wherePivotNotIn(
                new Expression(Sql::raw("tag_id || '_' || type")),
                vec['1_t1'],
            )
            ->get();

        self::assertCount(1, $tags);
        self::assertSame(2, C\firstx($tags)->getKey());
    }

    public async function testQualifiedColumnExpression(): Awaitable<void> {
        $db = await self::seedData();

        $tags = await (await Models\DbtExPost::query($db)->findOrFail(2))
            ->tags()
            ->wherePivotNotIn(
                new Expression(Sql::raw(
                    "dbt_ex_taggables.tag_id || '_' || dbt_ex_taggables.type",
                )),
                vec['2_t2'],
            )
            ->get();

        self::assertCount(1, $tags);
        self::assertSame(3, C\firstx($tags)->getKey());
    }

    public async function testGlobalScopesAreAppliedToBelongsToManyRelation(
    ): Awaitable<void> {
        $db = await self::seedData();
        $post = await Models\DbtExPost::query($db)->firstOrFail();
        Models\DbtExTag::addGlobalScope('default', $_ ==> {
            throw new \Exception('Default global scope.');
        });

        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $post->tags()->get(),
            'Default global scope.',
        );
    }

    public async function testGlobalScopesCanBeRemovedFromBelongsToManyRelation(
    ): Awaitable<void> {
        $db = await self::seedData();
        $post = await Models\DbtExPost::query($db)->firstOrFail();
        Models\DbtExTag::addGlobalScope('default', $_ ==> {
            throw new \Exception('Default global scope.');
        });

        self::assertNotEmpty(await $post->tags()->withoutGlobalScopes()->get());
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_expression_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyExpressionTest())->run();
}
