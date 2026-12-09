namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Eloquent\Relations\HasManyThrough;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasManyThroughCreateOrFirstTest.php.
 *
 * The parent, pivot and child models are the generated fixtures
 * DbtTcofParent, DbtTcofPivot and DbtTcofChild over in-memory SQLite;
 * the parent reaches its children through the pivot rows.
 *
 * Hack-forced differences:
 * - The relation's creation methods take the child's typed insert shape
 *   and the values its typed update shape.
 * - The fixture's pivot_id is NOT NULL DEFAULT 0, since the generated
 *   through relation needs non-null keys, so a child created through the
 *   relation reads pivot_id 0 where Laravel leaves it null.
 * - The relation matches through a pivot subquery instead of a join, so
 *   models carry no laravel_through_key attribute and the toArray()
 *   comparisons leave it out.
 * - There is no Carbon::setTestNow(), so toArray() comparisons check the
 *   stored columns and that both timestamps were filled. A saved model
 *   reads its stored row back, so every column is in toArray().
 *
 * Left out: the closure form of $values, which is a typed shape here.
 */
final class DatabaseEloquentHasManyThroughCreateOrFirstTest extends TestCase {
    private ?Connection $db;

    private async function open(): Awaitable<void> {
        $db = await SQLiteConnector::open(':memory:');
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_tcof_pivots (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, parent_id INTEGER NOT NULL)',
        ));
        await $db->execute(Sql::raw(
            'CREATE TABLE dbt_tcof_children (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, pivot_id INTEGER NOT NULL DEFAULT 0, attr VARCHAR NOT NULL UNIQUE, val VARCHAR NULL, created_at DATETIME NULL, updated_at DATETIME NULL)',
        ));
        await Models\DbtTcofPivot::query($db)->insert(vec[
            shape('id' => 456, 'parent_id' => 123),
            shape('id' => 457, 'parent_id' => 999),
        ]);
        $this->db = $db;
    }

    <<__Override>>
    protected function tearDown(): void {
        Models\DbtTcofChild::flushEventListeners();
    }

    private function connection(): Connection {
        $db = $this->db;
        invariant($db is nonnull, 'open() runs first');
        return $db;
    }

    private function children(): HasManyThrough<
        Models\DbtTcofChildFields,
        Models\DbtTcofChild,
        Models\DbtTcofChildRelations,
        Models\DbtTcofParent,
        Models\DbtTcofChildQuery,
        int,
    > {
        $parent = new Models\DbtTcofParent($this->connection());
        $parent->id = 123;
        $parent->exists = true;
        return $parent->children();
    }

    private static async function insert(
        Connection $db,
        string $val,
        int $pivot,
    ): Awaitable<void> {
        await Models\DbtTcofChild::query($db)->insert(vec[shape(
            'attr' => 'foo',
            'val' => $val,
            'pivot_id' => $pivot,
            'created_at' => '2023-01-01 00:00:00',
            'updated_at' => '2023-01-01 00:00:00',
        )]);
    }

    private function seed(string $val, int $pivot): Awaitable<void> {
        return self::insert($this->connection(), $val, $pivot);
    }

    // Another process creates the record right before this one inserts.
    private function competingInsert(string $val, int $pivot): void {
        $db = $this->connection();
        Models\DbtTcofChild::creating(async $_ ==> {
            Models\DbtTcofChild::flushEventListeners();
            await self::insert($db, $val, $pivot);
            return null;
        });
    }

    private function rows(): Awaitable<int> {
        return Models\DbtTcofChild::query($this->connection())->count();
    }

    private static function assertCreated(
        Models\DbtTcofChild $result,
        string $val,
    ): void {
        self::assertTrue($result->wasRecentlyCreated);
        $array = $result->toArray();
        self::assertSame(1, ($array['id'] ?? null));
        self::assertSame('foo', ($array['attr'] ?? null));
        self::assertSame($val, ($array['val'] ?? null));
        self::assertNotNull(($array['created_at'] ?? null));
        self::assertSame(
            ($array['created_at'] ?? null),
            ($array['updated_at'] ?? null),
        );
    }

    public async function testCreateOrFirstMethodCreatesNewRecord(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->children()
            ->createOrFirst(shape('attr' => 'foo'), shape('val' => 'bar'));

        self::assertCreated($result, 'bar');
        self::assertSame(1, await $this->rows());
    }

    public async function testCreateOrFirstMethodRetrievesExistingRecord(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed('bar', 456);

        $result = await $this->children()
            ->createOrFirst(shape('attr' => 'foo'), shape('val' => 'bar'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame(456, $result->pivot_id);
        self::assertSame('foo', $result->attr);
        self::assertSame('bar', $result->val);
        self::assertSame(1, await $this->rows());
    }

    public async function testFirstOrCreateMethodCreatesNewRecord(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->children()
            ->firstOrCreate(shape('attr' => 'foo'), shape('val' => 'bar'));

        self::assertCreated($result, 'bar');
        self::assertSame(1, await $this->rows());
    }

    public async function testFirstOrCreateMethodRetrievesExistingRecord(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed('bar', 456);

        $result = await $this->children()
            ->firstOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame('bar', $result->val);
        self::assertSame(1, await $this->rows());
    }

    public async function testFirstOrCreateMethodRetrievesRecordCreatedJustNow(
    ): Awaitable<void> {
        await $this->open();
        $this->competingInsert('bar', 456);

        $result = await $this->children()
            ->firstOrCreate(shape('attr' => 'foo'), shape('val' => 'bar'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame(456, $result->pivot_id);
        self::assertSame(1, await $this->rows());
    }

    public async function testFirstOrCreateThrowsWhenAnotherParentsRecordHoldsTheUniqueValue(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed('bar', 457);

        await self::assertThrowsAsync(
            \Illuminate\Database\UniqueConstraintViolationException::class,
            () ==> $this->children()
                ->firstOrCreate(shape('attr' => 'foo'), shape('val' => 'bar')),
        );
    }

    public async function testUpdateOrCreateMethodCreatesNewRecord(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->children()
            ->updateOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertCreated($result, 'baz');
        self::assertSame(1, await $this->rows());
    }

    public async function testUpdateOrCreateMethodUpdatesExistingRecord(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed('bar', 456);

        $result = await $this->children()
            ->updateOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame('baz', $result->val);
        self::assertSame(
            'baz',
            await Models\DbtTcofChild::query($this->connection())
                ->where(#id, 1)
                ->value(#val),
        );
        self::assertSame(1, await $this->rows());
    }

    public async function testUpdateOrCreateMethodUpdatesRecordCreatedJustNow(
    ): Awaitable<void> {
        await $this->open();
        $this->competingInsert('baz', 456);

        $result = await $this->children()
            ->updateOrCreate(shape('attr' => 'foo'), shape('val' => 'baz'));

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame(
            'baz',
            await Models\DbtTcofChild::query($this->connection())
                ->where(#id, 1)
                ->value(#val),
        );
        self::assertSame(1, await $this->rows());
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_has_many_through_create_or_first_test(
): Awaitable<void> {
    await (new DatabaseEloquentHasManyThroughCreateOrFirstTest())->run();
}
