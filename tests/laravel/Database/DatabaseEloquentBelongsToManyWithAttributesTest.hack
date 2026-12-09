namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Str;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyWithAttributesTest.php.
 *
 * ManyToManyWithAttributesPost and ManyToManyWithAttributesTag become the
 * generated DbtWaPost and DbtWaTag over in-memory SQLite, with the pivot
 * tables dbt_wa_pivot and dbt_wa_taggables (morph alias "wa_post").
 *
 * Hack-forced differences:
 * - Relations are generated from the schema, so the withAttributes() and
 *   withPivotValue() calls Laravel's relation methods make are made on
 *   the generated relation by the metaTags(), morphedTags() and
 *   morphedPosts() helpers here.
 * - visible is an int column (Laravel casts a boolean), so the pending
 *   value is 1. The generated model has no visible property, since the
 *   name is the model's $visible, so it is read with getAttribute().
 * - DatabaseEloquentBelongsToManyWithAttributesPendingTest.php is the
 *   sealed subclass whose withAttributes() calls add no where clause; its
 *   cases are these, named "PendingAttributes" for "WithAttributes".
 * - The where clauses are checked in the compiled SQL, unquoted, as Laravel's
 *   wheres array has no counterpart, and the morph type is the alias.
 */
<<__Sealed(DatabaseEloquentBelongsToManyWithAttributesPendingTest::class)>>
class DatabaseEloquentBelongsToManyWithAttributesTest extends TestCase {
    protected static function asConditions(): bool {
        return true;
    }

    public async function testCreatesWithAttributesAndPivotValues(
    ): Awaitable<void> {
        $db = await self::db();
        $post = await Models\DbtWaPost::create(shape(), $db);
        $tag = await self::metaTags($post)
            ->create(shape('name' => 'long article'));

        self::assertSame('long article', $tag->name);
        self::assertSame(1, $tag->getAttribute(#visible));

        $pivot = await $db->selectOne(Sql::raw('SELECT * FROM dbt_wa_pivot'));
        self::assertSame('meta', $pivot['type'] ?? null);
        self::assertSame($post->id, (int)($pivot['post_id'] ?? 0));
        self::assertSame($tag->id, (int)($pivot['tag_id'] ?? 0));
    }

    public async function testQueriesWithAttributesAndPivotValues(
    ): Awaitable<void> {
        $db = await self::db();
        $post = new Models\DbtWaPost($db, shape('id' => 2));
        $sql = self::metaTags($post)->toRawSql()
            |> self::unquoted($$);

        self::assertSame(
            static::asConditions(),
            Str\contains($sql, 'visible = 1'),
        );
        self::assertStringContainsString('type = meta', $sql);
    }

    public async function testMorphToManyWithAttributes(): Awaitable<void> {
        $db = await self::db();
        $post = await Models\DbtWaPost::create(shape('id' => 2), $db);
        $sql = self::morphedTags($post)->toRawSql()
            |> self::unquoted($$);

        self::assertSame(
            static::asConditions(),
            Str\contains($sql, 'visible = 1'),
        );
        self::assertStringContainsString('type = meta', $sql);
        self::assertStringContainsString('taggable_type = wa_post', $sql);
        self::assertStringContainsString('taggable_id = 2', $sql);

        $tag = await self::morphedTags($post)
            ->create(shape('name' => 'new tag'));

        self::assertSame(1, $tag->getAttribute(#visible));
        self::assertSame('new tag', $tag->name);
        self::assertSame(
            $tag->id,
            (await self::morphedTags($post)->first())?->id,
        );
    }

    public async function testMorphedByManyWithAttributes(): Awaitable<void> {
        $db = await self::db();
        $tag = new Models\DbtWaTag($db, shape('id' => 4, 'name' => 'tag'));
        $sql = $tag->morphedPosts()
            ->withAttributes(#title, 'Title!', static::asConditions())
            ->withPivotValue('type', 'meta')
            ->toRawSql()
            |> self::unquoted($$);

        self::assertSame(
            static::asConditions(),
            Str\contains($sql, 'title = Title!'),
        );
        self::assertStringContainsString('type = meta', $sql);
        self::assertStringContainsString('taggable_type = wa_post', $sql);
        self::assertStringContainsString('tag_id = 4', $sql);
    }

    private static function metaTags(
        Models\DbtWaPost $post,
    ): \Illuminate\Database\Eloquent\Relations\BelongsToMany<
        Models\DbtWaTagFields,
        Models\DbtWaTag,
        Models\DbtWaTagRelations,
        Models\DbtWaPost,
        Models\DbtWaTagQuery,
        int,
        Models\DbtWaPivot,
    > {
        return $post->metaTags()
            ->withAttributes(#visible, 1, static::asConditions())
            ->withPivotValue('type', 'meta');
    }

    private static function morphedTags(
        Models\DbtWaPost $post,
    ): \Illuminate\Database\Eloquent\Relations\MorphToMany<
        Models\DbtWaTagFields,
        Models\DbtWaTag,
        Models\DbtWaTagRelations,
        Models\DbtWaPost,
        Models\DbtWaTagQuery,
        int,
        Models\DbtWaTaggable,
    > {
        return $post->morphedTags()
            ->withAttributes(#visible, 1, static::asConditions())
            ->withPivotValue('type', 'meta');
    }

    // The SQL without identifier and string quotes.
    private static function unquoted(string $sql): string {
        return Str\replace_every($sql, dict['`' => '', '"' => '', "'" => '']);
    }

    private static async function db(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_wa_posts (id INTEGER PRIMARY KEY AUTOINCREMENT, title VARCHAR(255) NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_wa_tags (id INTEGER PRIMARY KEY AUTOINCREMENT, name VARCHAR(255) NOT NULL, visible INTEGER NOT NULL DEFAULT 0)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_wa_pivot (post_id INTEGER NOT NULL, tag_id INTEGER NOT NULL, type VARCHAR(255) NOT NULL, PRIMARY KEY (post_id, tag_id))',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_wa_taggables (taggable_type VARCHAR(255) NOT NULL, taggable_id INTEGER NOT NULL, tag_id INTEGER NOT NULL, type VARCHAR(255) NOT NULL, PRIMARY KEY (tag_id, taggable_id, taggable_type))',
        ));
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_with_attributes_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyWithAttributesTest())->run();
}
