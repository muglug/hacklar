namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Database\Eloquent\Relations\Relation;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentRelationTest.php.
 *
 * The stub models become the generated DbtRwaModel over in-memory SQLite:
 * its child (has one on parent_id) relation is the HasOne the touch cases
 * build, and its relations stand in for the stubs' 'foo', 'bar' and
 * 'bam' (children, child and relatables).
 *
 * Hack-forced differences:
 * - Relations are set and unset by their generated labels, with values of
 *   the relation's type.
 * - Carbon::setTestNow() has no counterpart, so the touch cases check
 *   that updated_at was set rather than its frozen value.
 * - withoutRelation() takes one relation; testWithoutRelationWithArray
 *   chains two calls, each of which returns a copy.
 * - The morph map is keyed by string alias, so testGetMorphedModel leaves
 *   out the numeric alias 1 and the null alias.
 *
 * Left out:
 * - testSetRelationFail: setRelation() takes the relation's typed value,
 *   so a non-model value does not typecheck.
 * - testCanDisableTouchingForSpecificModel and
 *   testParentModelIsNotTouchedWhenChildModelIsIgnored: the related model
 *   of a generated relation is the generated class, not a stub subclass
 *   the case can ignore separately.
 * - testSettingMorphMapWithNumericArrayUsesTheTableNames and
 *   testSettingMorphMapWithNumericKeys: morphMap() takes an alias map;
 *   a list of classes or numeric aliases does not typecheck.
 * - testMacroable: relation macros are runtime magic.
 */
final class DatabaseEloquentRelationTest extends TestCase {
    <<__Override>>
    protected function tearDown(): void {
        Relation::morphMap(dict[], false);
    }

    public async function testUnsetExistingRelation(): Awaitable<void> {
        $db = await self::db();
        $parent = new Models\DbtRwaModel($db);
        $relation = new Models\DbtRwaModel($db);
        $parent->setRelation(Models\DbtRwaModelRelations::child, $relation);
        $parent->unsetRelation(Models\DbtRwaModelRelations::child);
        self::assertFalse(
            $parent->relationLoaded(Models\DbtRwaModelRelations::child),
        );
    }

    public async function testTouchMethodUpdatesRelatedTimestamps(
    ): Awaitable<void> {
        $db = await self::db();
        $relation = self::newHasOne($db);

        await $relation->touch();

        self::assertNotNull(await self::updatedAt($db));
    }

    public async function testCanDisableParentTouchingForAllModels(
    ): Awaitable<void> {
        $db = await self::db();

        self::assertFalse(Models\DbtRwaModel::isIgnoringTouch());

        await Model::withoutTouchingOn(
            vec[Model::class],
            async () ==> {
                self::assertTrue(Models\DbtRwaModel::isIgnoringTouch());

                await self::newHasOne($db)->touch();
            },
        );

        self::assertNull(await self::updatedAt($db));
        self::assertFalse(Models\DbtRwaModel::isIgnoringTouch());
    }

    public async function testIgnoredModelsStateIsResetWhenThereAreExceptions(
    ): Awaitable<void> {
        self::assertFalse(Models\DbtRwaModel::isIgnoringTouch());

        try {
            await Models\DbtRwaModel::withoutTouching(async () ==> {
                self::assertTrue(Models\DbtRwaModel::isIgnoringTouch());

                throw new \Exception();
            });

            self::fail('Exception was not thrown');
        } catch (\Exception $_) {
            // Does nothing.
        }

        self::assertFalse(Models\DbtRwaModel::isIgnoringTouch());
    }

    public function testGetMorphedModel(): void {
        Relation::morphMap(dict['user' => Models\DbtRwaModel::class]);

        self::assertSame(
            Models\DbtRwaModel::class,
            Relation::getMorphedModel('user'),
        );
        self::assertNull(Relation::getMorphedModel('does_not_exist'));
    }

    public function testGetMorphAlias(): void {
        Relation::morphMap(dict['user' => Models\DbtRwaModel::class]);

        self::assertSame(
            'user',
            Relation::getMorphAlias(Models\DbtRwaModel::class),
        );
        self::assertSame(
            Models\DbtWaTag::class,
            Relation::getMorphAlias(Models\DbtWaTag::class),
        );
    }

    public async function testWithoutRelations(): Awaitable<void> {
        $db = await self::db();
        $original = new Models\DbtRwaModel($db);
        $baz = new Models\DbtRwaModel($db);

        $original->setRelation(Models\DbtRwaModelRelations::child, $baz);

        self::assertSame(
            $baz,
            $original->getRelation(Models\DbtRwaModelRelations::child),
        );

        $model = $original->withoutRelations();

        self::assertInstanceOf(Models\DbtRwaModel::class, $model);
        self::assertTrue(
            $original->relationLoaded(Models\DbtRwaModelRelations::child),
        );
        self::assertFalse(
            $model->relationLoaded(Models\DbtRwaModelRelations::child),
        );

        $model = $original->unsetRelations();

        self::assertInstanceOf(Models\DbtRwaModel::class, $model);
        self::assertFalse(
            $original->relationLoaded(Models\DbtRwaModelRelations::child),
        );
        self::assertFalse(
            $model->relationLoaded(Models\DbtRwaModelRelations::child),
        );
    }

    public async function testWithoutRelation(): Awaitable<void> {
        $db = await self::db();
        $original = new Models\DbtRwaModel($db);

        $original->setRelation(
            Models\DbtRwaModelRelations::child,
            new Models\DbtRwaModel($db),
        );
        $original->setRelation(Models\DbtRwaModelRelations::children, vec[]);

        $model = $original->withoutRelation(Models\DbtRwaModelRelations::child);

        self::assertInstanceOf(Models\DbtRwaModel::class, $model);
        self::assertNotSame($model, $original);
        self::assertTrue(
            $original->relationLoaded(Models\DbtRwaModelRelations::child),
        );
        self::assertTrue(
            $original->relationLoaded(Models\DbtRwaModelRelations::children),
        );
        self::assertFalse(
            $model->relationLoaded(Models\DbtRwaModelRelations::child),
        );
        self::assertTrue(
            $model->relationLoaded(Models\DbtRwaModelRelations::children),
        );
    }

    public async function testWithoutRelationWithArray(): Awaitable<void> {
        $db = await self::db();
        $original = new Models\DbtRwaModel($db);

        $original->setRelation(
            Models\DbtRwaModelRelations::child,
            new Models\DbtRwaModel($db),
        );
        $original->setRelation(Models\DbtRwaModelRelations::children, vec[]);
        $original->setRelation(Models\DbtRwaModelRelations::relatables, vec[]);

        $model = $original
            ->withoutRelation(Models\DbtRwaModelRelations::child)
            ->withoutRelation(Models\DbtRwaModelRelations::children);

        self::assertTrue(
            $original->relationLoaded(Models\DbtRwaModelRelations::child),
        );
        self::assertTrue(
            $original->relationLoaded(Models\DbtRwaModelRelations::children),
        );
        self::assertTrue(
            $original->relationLoaded(Models\DbtRwaModelRelations::relatables),
        );
        self::assertFalse(
            $model->relationLoaded(Models\DbtRwaModelRelations::child),
        );
        self::assertFalse(
            $model->relationLoaded(Models\DbtRwaModelRelations::children),
        );
        self::assertTrue(
            $model->relationLoaded(Models\DbtRwaModelRelations::relatables),
        );
    }

    public async function testIsRelationIgnoresAttribute(): Awaitable<void> {
        $model = new Models\DbtRwaModel(await self::db());

        self::assertTrue($model->isRelation('child'));
        self::assertFalse($model->isRelation('label'));
    }

    // A child row of parent 1, and the parent's child relation.
    private static function newHasOne(
        Connection $db,
    ): \Illuminate\Database\Eloquent\Relations\HasOne<
        Models\DbtRwaModelFields,
        Models\DbtRwaModel,
        Models\DbtRwaModel,
        Models\DbtRwaModelQuery,
        ?int,
        Models\DbtRwaModelParentIdCreateAttributes,
    > {
        return (new Models\DbtRwaModel($db, shape('id' => 1)))->child();
    }

    private static async function updatedAt(Connection $db): Awaitable<mixed> {
        $row = await $db->selectOne(Sql::raw(
            'select "updated_at" from "dbt_rwa_models" where "parent_id" = 1',
        ));
        return $row['updated_at'] ?? null;
    }

    private static async function db(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_rwa_models (id INTEGER PRIMARY KEY AUTOINCREMENT, parent_id INTEGER NULL, relatable_type VARCHAR(255) NULL, relatable_id INTEGER NULL, is_admin BOOLEAN NOT NULL DEFAULT 0, label VARCHAR(255) NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await $db->execute(
            Sql::raw('INSERT INTO dbt_rwa_models (parent_id) VALUES (1)'),
        );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_relation_test(): Awaitable<void> {
    await (new DatabaseEloquentRelationTest())->run();
}
