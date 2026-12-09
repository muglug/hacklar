namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Str;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasOneOrManyWithAttributesTest.php.
 * DatabaseEloquentHasOneOrManyWithAttributesPendingTest.php is its sealed
 * subclass, whose withAttributes() calls add no where clauses.
 *
 * RelatedWithAttributesModel becomes the generated DbtRwaModel over
 * in-memory SQLite, with children (has many) and child (has one) on
 * parent_id, and relatables (morph many) and relatableOne (morph one) on
 * relatable_type and relatable_id under the morph alias "rwa".
 *
 * Hack-forced differences:
 * - withAttributes() takes one column label and its typed value per call,
 *   so the columns are the table's own: label for Laravel's 'a key' and
 *   'attr', and label, is_admin and created_at for 'a', 'b' and 'c' in
 *   testAttributesCanBeAppended. testSingleAttributeApi is that same call.
 * - The where clauses are checked in the compiled SQL, as Laravel's
 *   wheres array has no counterpart.
 * - The morph type is the alias "rwa", where Laravel stores the class name.
 * - is_admin is an int column with no boolean cast, so
 *   testHasManyAddsCastedAttributes checks the stored 1.
 * - testWheresAreSet (testWheresAreNotSet in the pending test) checks
 *   whether the where clause is there by the subclass's asConditions().
 */
<<__Sealed(DatabaseEloquentHasOneOrManyWithAttributesPendingTest::class)>>
class DatabaseEloquentHasOneOrManyWithAttributesTest extends TestCase {
    protected static function asConditions(): bool {
        return true;
    }

    public async function testHasManyAddsAttributes(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->children()
            ->withAttributes(#label, 'the value', static::asConditions());

        $relatedModel = $relationship->make(shape());

        self::assertSame(123, $relatedModel->getAttribute(#parent_id));
        self::assertSame('the value', $relatedModel->getAttribute(#label));
    }

    public async function testHasOneAddsAttributes(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->child()
            ->withAttributes(#label, 'the value', static::asConditions());

        $relatedModel = $relationship->make(shape());

        self::assertSame(123, $relatedModel->getAttribute(#parent_id));
        self::assertSame('the value', $relatedModel->getAttribute(#label));
    }

    public async function testMorphManyAddsAttributes(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->relatablesRelation()
            ->withAttributes(#label, 'the value', static::asConditions());

        $relatedModel = $relationship->make(shape());

        self::assertSame(123, $relatedModel->getAttribute(#relatable_id));
        self::assertSame('rwa', $relatedModel->getAttribute(#relatable_type));
        self::assertSame('the value', $relatedModel->getAttribute(#label));
    }

    public async function testMorphOneAddsAttributes(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->relatableOneRelation()
            ->withAttributes(#label, 'the value', static::asConditions());

        $relatedModel = $relationship->make(shape());

        self::assertSame(123, $relatedModel->getAttribute(#relatable_id));
        self::assertSame('rwa', $relatedModel->getAttribute(#relatable_type));
        self::assertSame('the value', $relatedModel->getAttribute(#label));
    }

    public async function testWithAttributesCanBeOverridden(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->children()
            ->withAttributes(#label, 'a value', static::asConditions());

        $relatedModel = $relationship->make(shape('label' => 'the value'));

        self::assertSame('the value', $relatedModel->getAttribute(#label));
    }

    public async function testQueryingDoesNotBreakWither(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->children()
            ->where(#label, 'the value')
            ->withAttributes(#label, 'the value', static::asConditions());

        $relatedModel = $relationship->make(shape());

        self::assertSame(123, $relatedModel->getAttribute(#parent_id));
        self::assertSame('the value', $relatedModel->getAttribute(#label));
    }

    public async function testAttributesCanBeAppended(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->children()
            ->withAttributes(#label, 'A', static::asConditions())
            ->withAttributes(#is_admin, 1, static::asConditions())
            ->withAttributes(#label, 'AA', static::asConditions());

        $relatedModel = $relationship->make(shape(
            'is_admin' => 0,
            'created_at' => 'C',
        ));

        self::assertSame('AA', $relatedModel->getAttribute(#label));
        self::assertSame(0, $relatedModel->getAttribute(#is_admin));
        self::assertSame(
            'C',
            $relatedModel->getAttributes()['created_at'] ?? null,
        );
    }

    public async function testWheresAreSet(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->children()
            ->withAttributes(#label, 'the value', static::asConditions());

        $sql = Str\replace_every(
            $relationship->getQuery()->toRawSql(),
            dict['`' => '', '"' => '', "'" => ''],
        );

        self::assertSame(
            static::asConditions(),
            Str\contains($sql, 'label = the value'),
        );

        // Ensure this doesn't break the default where either.
        self::assertTrue(Str\contains($sql, 'parent_id = 123'));
    }

    public async function testNullValueIsAccepted(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->children()
            ->withAttributes(#label, null, static::asConditions());

        $sql = Str\replace_every(
            $relationship->getQuery()->toRawSql(),
            dict['`' => '', '"' => '', "'" => ''],
        );
        $relatedModel = $relationship->make(shape());

        self::assertNull($relatedModel->getAttribute(#label));

        self::assertSame(
            static::asConditions(),
            Str\contains(Str\lowercase($sql), 'label is null'),
        );
    }

    public async function testOneKeepsAttributesFromHasMany(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->children()
            ->withAttributes(#label, 'the value', static::asConditions())
            ->one();

        $relatedModel = $relationship->make(shape());

        self::assertSame(123, $relatedModel->getAttribute(#parent_id));
        self::assertSame('the value', $relatedModel->getAttribute(#label));
    }

    public async function testOneKeepsAttributesFromMorphMany(
    ): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->relatablesRelation()
            ->withAttributes(#label, 'the value', static::asConditions())
            ->one();

        $relatedModel = $relationship->make(shape());

        self::assertSame(123, $relatedModel->getAttribute(#relatable_id));
        self::assertSame('rwa', $relatedModel->getAttribute(#relatable_type));
        self::assertSame('the value', $relatedModel->getAttribute(#label));
    }

    public async function testHasManyAddsCastedAttributes(): Awaitable<void> {
        $parent = await self::parent(123);

        $relationship = $parent->children()
            ->withAttributes(#is_admin, 1, static::asConditions());

        $relatedModel = $relationship->make(shape());

        self::assertSame(123, $relatedModel->getAttribute(#parent_id));
        self::assertSame(1, $relatedModel->getAttribute(#is_admin));
    }

    public async function testHasManyForceCreateAddsAttributes(
    ): Awaitable<void> {
        $parent = await self::parent(123);

        $relatedModel = await $parent->children()
            ->withAttributes(#is_admin, 1, static::asConditions())
            ->forceCreate(shape());

        self::assertSame(123, $relatedModel->getAttribute(#parent_id));
        self::assertSame(1, (await $relatedModel->fresh())?->is_admin);
    }

    public async function testMorphManyForceCreateAddsAttributes(
    ): Awaitable<void> {
        $parent = await self::parent(123);

        $relatedModel = await $parent->relatablesRelation()
            ->withAttributes(#is_admin, 1, static::asConditions())
            ->forceCreate(shape());

        self::assertSame(123, $relatedModel->getAttribute(#relatable_id));
        self::assertSame('rwa', $relatedModel->getAttribute(#relatable_type));
        self::assertSame(1, (await $relatedModel->fresh())?->is_admin);
    }

    private static async function parent(
        int $id,
    ): Awaitable<Models\DbtRwaModel> {
        $db = await self::db();
        return new Models\DbtRwaModel($db, shape('id' => $id));
    }

    private static async function db(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_rwa_models (id INTEGER PRIMARY KEY AUTOINCREMENT, parent_id INTEGER NULL, relatable_type VARCHAR(255) NULL, relatable_id INTEGER NULL, is_admin BOOLEAN NOT NULL DEFAULT 0, label VARCHAR(255) NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_has_one_or_many_with_attributes_test(
): Awaitable<void> {
    await (new DatabaseEloquentHasOneOrManyWithAttributesTest())->run();
}
