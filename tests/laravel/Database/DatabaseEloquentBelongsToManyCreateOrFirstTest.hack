namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\Vec;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentBelongsToManyCreateOrFirstTest.php.
 *
 * The source, related and pivot tables are the generated DbtBcof*
 * fixtures over in-memory SQLite; the source model is an unsaved
 * DbtBcofSource with id 123.
 *
 * Hack-forced differences:
 * - The values are the related model's typed update shape.
 * - There is no Carbon::setTestNow(), so created rows are checked for
 *   filled timestamps rather than 2023-01-01; the toArray() checks
 *   compare the related columns and leave out the loaded pivot.
 * - Pivot writes lock the parent row and require it to exist, so the
 *   source table has a row 123, where Laravel's source model is unsaved.
 * - The pivot table's (source_id, related_id) key is its primary key, and
 *   pivots() orders by it rather than rowid, which gives the same order
 *   here.
 *
 * Left out:
 * - The closure form of $values (the createOrFirstValues closure and the
 *   two ...AcceptsClosureValues... cases): values are a typed shape.
 */
final class DatabaseEloquentBelongsToManyCreateOrFirstTest extends TestCase {
    private ?Connection $db = null;

    private async function open(): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_bcof_related (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, attr VARCHAR NOT NULL UNIQUE, val VARCHAR NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_bcof_pivot (source_id INTEGER NOT NULL, related_id INTEGER NOT NULL, PRIMARY KEY (source_id, related_id))',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_bcof_sources (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL)',
        ));
        await $db->execute(
            Sql::raw('INSERT INTO dbt_bcof_sources (id) VALUES (123)'),
        );
        $this->db = $db;
    }

    private function related(
    ): \Illuminate\Database\Eloquent\Relations\BelongsToMany<
        Models\DbtBcofRelatedFields,
        Models\DbtBcofRelated,
        Models\DbtBcofRelatedRelations,
        Models\DbtBcofSource,
        Models\DbtBcofRelatedQuery,
        int,
        Models\DbtBcofPivot,
    > {
        $source = new Models\DbtBcofSource($this->db as nonnull);
        $source->id = 123;
        $source->exists = true;
        return $source->related();
    }

    private async function seedRelated(string $val): Awaitable<void> {
        await Models\DbtBcofRelated::query($this->db as nonnull)->insert(vec[
            shape(
                'attr' => 'foo',
                'val' => $val,
                'created_at' => '2023-01-01 00:00:00',
                'updated_at' => '2023-01-01 00:00:00',
            ),
        ]);
    }

    private async function seedPivot(
        int $source,
        int $related,
    ): Awaitable<void> {
        await Models\DbtBcofPivot::query($this->db as nonnull)
            ->insert(
                vec[shape('source_id' => $source, 'related_id' => $related)],
            );
    }

    private async function pivots(): Awaitable<vec<(int, int)>> {
        $rows = await Models\DbtBcofPivot::query($this->db as nonnull)
            ->orderBy(#related_id)
            ->orderBy(#source_id, \Hacklar\Direction::DESC)
            ->get();
        return
            Vec\map($rows, $row ==> tuple($row->source_id, $row->related_id));
    }

    private async function relatedRows(): Awaitable<int> {
        return
            await Models\DbtBcofRelated::query($this->db as nonnull)->count();
    }

    private async function storedVal(): Awaitable<?string> {
        return await Models\DbtBcofRelated::query($this->db as nonnull)
            ->value(#val);
    }

    private static function assertCreated(Models\DbtBcofRelated $result): void {
        self::assertTrue($result->wasRecentlyCreated);
        $array = $result->toArray();
        self::assertSame(1, $array['id'] ?? null);
        self::assertSame('foo', $array['attr'] ?? null);
        self::assertSame('bar', $array['val'] ?? null);
        self::assertNotNull($array['created_at'] ?? null);
        self::assertNotNull($array['updated_at'] ?? null);
    }

    private static function assertSeeded(Models\DbtBcofRelated $result): void {
        self::assertFalse($result->wasRecentlyCreated);
        $array = $result->toArray();
        self::assertSame(1, $array['id'] ?? null);
        self::assertSame('foo', $array['attr'] ?? null);
        self::assertSame('bar', $array['val'] ?? null);
        self::assertSame(
            '2023-01-01T00:00:00.000000Z',
            $array['created_at'] ?? null,
        );
        self::assertSame(
            '2023-01-01T00:00:00.000000Z',
            $array['updated_at'] ?? null,
        );
    }

    public async function testCreateOrFirstMethodCreatesNewRelated(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->related()
            ->createOrFirst(shape('attr' => 'foo'), shape('val' => 'bar'));

        self::assertCreated($result);
        self::assertSame(vec[tuple(123, 1)], await $this->pivots());
    }

    public async function testCreateOrFirstMethodAssociatesExistingRelated(
    ): Awaitable<void> {
        await $this->open();
        await $this->seedRelated('bar');

        $result = await $this->related()
            ->createOrFirst(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertSeeded($result);
        self::assertSame(1, await $this->relatedRows());
        self::assertSame(vec[tuple(123, 1)], await $this->pivots());
    }

    public async function testFirstOrCreateMethodRetrievesExistingRelatedAlreadyAssociated(
    ): Awaitable<void> {
        await $this->open();
        await $this->seedRelated('bar');
        await $this->seedPivot(123, 1);

        $result = await $this->related()
            ->firstOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertSeeded($result);
        self::assertSame(vec[tuple(123, 1)], await $this->pivots());
    }

    public async function testCreateOrFirstMethodRetrievesExistingRelatedAssociatedJustNow(
    ): Awaitable<void> {
        // The related record exists and is already attached, so neither the
        // insert nor the attach can succeed...
        await $this->open();
        await $this->seedRelated('bar');
        await $this->seedPivot(123, 1);

        $result = await $this->related()
            ->createOrFirst(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertSeeded($result);
        self::assertSame(vec[tuple(123, 1)], await $this->pivots());
    }

    public async function testFirstOrCreateMethodRetrievesExistingRelatedAndAssociatesIt(
    ): Awaitable<void> {
        await $this->open();
        await $this->seedRelated('bar');

        $result = await $this->related()
            ->firstOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame('bar', $result->val);
        self::assertSame(1, await $this->relatedRows());
        self::assertSame(vec[tuple(123, 1)], await $this->pivots());
    }

    public async function testFirstOrCreateMethodAssociatesRelatedOwnedByAnotherSource(
    ): Awaitable<void> {
        await $this->open();
        await $this->seedRelated('bar');
        await $this->seedPivot(999, 1);

        $result = await $this->related()
            ->firstOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame(1, await $this->relatedRows());
        self::assertSame(
            vec[tuple(999, 1), tuple(123, 1)],
            await $this->pivots(),
        );
    }

    public async function testFirstOrCreateMethodFallsBackToCreateOrFirst(
    ): Awaitable<void> {
        await $this->open();

        $result = await $this->related()
            ->firstOrCreate(shape('attr' => 'foo'), shape('val' => 'bar'));

        self::assertCreated($result);
        self::assertSame(1, await $this->relatedRows());
        self::assertSame(vec[tuple(123, 1)], await $this->pivots());
    }

    public async function testUpdateOrCreateMethodCreatesNewRelated(
    ): Awaitable<void> {
        await $this->open();

        $result = await $this->related()
            ->updateOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertTrue($result->wasRecentlyCreated);
        self::assertSame('baz', $result->val);
        self::assertSame('baz', await $this->storedVal());
        self::assertSame(vec[tuple(123, 1)], await $this->pivots());
    }

    public async function testUpdateOrCreateMethodUpdatesExistingRelated(
    ): Awaitable<void> {
        await $this->open();
        await $this->seedRelated('bar');
        await $this->seedPivot(123, 1);

        $result = await $this->related()
            ->updateOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame('baz', $result->val);
        self::assertSame('baz', await $this->storedVal());
        self::assertSame(1, await $this->relatedRows());
        self::assertSame(vec[tuple(123, 1)], await $this->pivots());
    }

    public async function testUpdateOrCreateMethodUpdatesRelatedOwnedByAnotherSourceAndAssociatesIt(
    ): Awaitable<void> {
        await $this->open();
        await $this->seedRelated('bar');
        await $this->seedPivot(999, 1);

        $result = await $this->related()
            ->updateOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame('baz', await $this->storedVal());
        self::assertSame(
            vec[tuple(999, 1), tuple(123, 1)],
            await $this->pivots(),
        );
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_belongs_to_many_create_or_first_test(
): Awaitable<void> {
    await (new DatabaseEloquentBelongsToManyCreateOrFirstTest())->run();
}
