namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework tests/Database/DatabaseEloquentHasManyCreateOrFirstTest.php.
 *
 * The parent and child models are the generated fixtures DbtCofParent and
 * DbtCofChild over in-memory SQLite, with a unique (parent_id, attr) key.
 * The "replicated" connection is a Hacklar\ReadWriteConnection, as
 * Connection::query() builds for a connection with a read PDO: a writer
 * whose reads go to a second in-memory database, so the replica has not
 * seen the writer's rows. The query-listener check of
 * testFirstOrCreateDoesNotTouchTheWriterWhenTheReplicaHasTheRecord counts
 * the writer's rows instead.
 *
 * Hack-forced differences:
 * - The relation's createOrFirst(), firstOrCreate() and updateOrCreate()
 *   take the child's typed insert shape, so the attributes carry
 *   parent_id; the relation query still constrains it. The values are
 *   the typed update shape.
 * - There is no Carbon::setTestNow(), so the toArray() comparisons check
 *   the stored columns and that both timestamps were filled.
 * - A saved model reads its stored row back, so a column left out of the
 *   insert is in toArray() as null.
 *
 * Left out:
 * - The closure form of $values (the createOrFirstValues data set's
 *   closure, testUpdateOrCreateMethodAcceptsClosureValuesAndUpdates and
 *   testFirstOrNewDoesNotInvokeClosureWhenRecordExists): values are a
 *   typed shape, not Closure|array.
 */
final class DatabaseEloquentHasManyCreateOrFirstTest extends TestCase {
    private ?Connection $default;
    private ?\Hacklar\ReadWriteConnection $replicated;
    private ?Connection $replica;

    // Laravel's setUp(): the default connection and a writer whose reads
    // go to a replica that has not caught up with it.
    private async function open(): Awaitable<void> {
        $schema = Sql::raw(
            'CREATE TABLE dbt_cof_children (id INTEGER PRIMARY KEY AUTOINCREMENT NOT NULL, parent_id INTEGER NOT NULL, attr VARCHAR NOT NULL, val VARCHAR NULL, created_at DATETIME NULL, updated_at DATETIME NULL, UNIQUE (parent_id, attr))',
        );
        $default = await SQLiteConnector::open(':memory:');
        await $default->execute($schema);
        $writer = await SQLiteConnector::open(':memory:');
        await $writer->execute($schema);
        $reader = await SQLiteConnector::open(':memory:');
        await $reader->execute($schema);
        $this->default = $default;
        $this->replicated =
            new \Hacklar\ReadWriteConnection($writer, $reader, false);
        $this->replica = $reader;
    }

    private function connection(string $name): \Hacklar\Executor {
        $db = $name === 'replicated' ? $this->replicated : $this->default;
        invariant($db is nonnull, 'open() opens both connections');
        return $db;
    }

    private function children(
        string $connection = 'default',
    ): \Illuminate\Database\Eloquent\Relations\HasMany<
        Models\DbtCofChildFields,
        Models\DbtCofChild,
        Models\DbtCofChildRelations,
        Models\DbtCofParent,
        Models\DbtCofChildQuery,
        int,
        Models\DbtCofChildParentIdCreateAttributes,
    > {
        $parent = new Models\DbtCofParent($this->connection($connection));
        $parent->id = 123;
        return $parent->children();
    }

    private static async function insert(
        \Hacklar\Executor $db,
        int $parent,
        string $val,
    ): Awaitable<void> {
        await Models\DbtCofChild::query($db)->insert(vec[shape(
            'parent_id' => $parent,
            'attr' => 'foo',
            'val' => $val,
            'created_at' => '2023-01-01 00:00:00',
            'updated_at' => '2023-01-01 00:00:00',
        )]);
    }

    private function seed(
        int $parent,
        string $val,
        string $connection = 'default',
    ): Awaitable<void> {
        return self::insert($this->connection($connection), $parent, $val);
    }

    private function seedReplica(int $parent, string $val): Awaitable<void> {
        $reader = $this->replica;
        invariant($reader is nonnull, 'open() opens the replica');
        return self::insert($reader, $parent, $val);
    }

    private async function fresh(
        string $connection = 'default',
        bool $onWriter = false,
    ): Awaitable<Models\DbtCofChild> {
        $query = $this->children($connection);
        if ($onWriter) $query->useWritePdo();
        return await $query->where(#attr, 'foo')->firstOrFail();
    }

    private async function rows(
        string $connection = 'default',
    ): Awaitable<int> {
        return await Models\DbtCofChild::query($this->connection($connection))
            ->useWritePdo()
            ->count();
    }

    private static function assertCreated(
        Models\DbtCofChild $result,
        ?string $val,
    ): void {
        self::assertTrue($result->wasRecentlyCreated);
        $array = $result->toArray();
        self::assertSame(1, ($array['id'] ?? null));
        self::assertSame(123, ($array['parent_id'] ?? null));
        self::assertSame('foo', ($array['attr'] ?? null));
        if ($val is null) {
            self::assertNull(($array['val'] ?? null));
        } else {
            self::assertSame($val, ($array['val'] ?? null));
        }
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
            ->createOrFirst(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'bar'),
            );

        self::assertCreated($result, 'bar');
        self::assertSame(1, await $this->rows());
    }

    public async function testCreateOrFirstMethodRetrievesExistingRecord(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(123, 'bar');

        $result = await $this->children()
            ->createOrFirst(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'baz'),
            );

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame('bar', $result->val);
        self::assertSame(1, await $this->rows());
    }

    public async function testFirstOrCreateMethodCreatesNewRecord(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->children()
            ->firstOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'bar'),
            );

        self::assertCreated($result, 'bar');
        self::assertSame(1, await $this->rows());
    }

    public async function testCreateOrFirstMethodCreatesNewRecordWithoutValues(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->children()
            ->createOrFirst(shape('parent_id' => 123, 'attr' => 'foo'));

        self::assertCreated($result, null);
    }

    public async function testFirstOrCreateMethodCreatesNewRecordWithoutValues(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->children()
            ->firstOrCreate(shape('parent_id' => 123, 'attr' => 'foo'));

        self::assertCreated($result, null);
    }

    public async function testFirstOrCreateMethodRetrievesExistingRecord(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(123, 'bar');

        $result = await $this->children()
            ->firstOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'baz'),
            );

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame('bar', $result->val);
        self::assertSame(1, await $this->rows());
    }

    public async function testFirstOrCreateMethodRetrievesRecordCreatedJustNow(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(123, 'bar', 'replicated');

        $result = await $this->children('replicated')
            ->firstOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'baz'),
            );

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame('bar', $result->val);
        self::assertSame(1, await $this->rows('replicated'));
    }

    public async function testFirstOrCreateRetriesWithinTheParentWhenAnotherParentHasTheSameRecord(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(999, 'other', 'replicated');
        await $this->seed(123, 'bar', 'replicated');

        $result = await $this->children('replicated')
            ->firstOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'baz'),
            );

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(123, $result->parent_id);
        self::assertSame('bar', $result->val);
    }

    public async function testFirstOrCreateDoesNotTouchTheWriterWhenTheReplicaHasTheRecord(
    ): Awaitable<void> {
        await $this->open();
        await $this->seedReplica(123, 'bar');

        $result = await $this->children('replicated')
            ->firstOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'baz'),
            );

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame('bar', $result->val);
        // The writer has no rows: nothing was inserted there.
        self::assertSame(0, await $this->rows('replicated'));
    }

    public async function testFirstOrCreateIgnoresRecordsOwnedByOtherParents(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(999, 'other');

        $result = await $this->children()
            ->firstOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'bar'),
            );

        self::assertTrue($result->wasRecentlyCreated);
        self::assertSame(123, $result->parent_id);
        self::assertSame('bar', $result->val);
        self::assertSame(2, await $this->rows());
    }

    public async function testCreateOrFirstIgnoresRecordsOwnedByOtherParents(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(999, 'other');

        $result = await $this->children()
            ->createOrFirst(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'bar'),
            );

        self::assertTrue($result->wasRecentlyCreated);
        self::assertSame(123, $result->parent_id);
        self::assertSame(2, await $this->rows());
    }

    public async function testUpdateOrCreateMethodCreatesNewRecord(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->children()
            ->updateOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'bar'),
            );

        self::assertCreated($result, 'bar');
        self::assertSame(1, await $this->rows());
    }

    public async function testUpdateOrCreateMethodUpdatesExistingRecord(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(123, 'bar');

        $result = await $this->children()
            ->updateOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'baz'),
            );

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame('baz', $result->val);
        self::assertSame('baz', (await $this->fresh())->val);
        self::assertSame(1, await $this->rows());
    }

    public async function testUpdateOrCreateMethodUpdatesRecordCreatedJustNow(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(123, 'bar', 'replicated');

        $result = await $this->children('replicated')
            ->updateOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'baz'),
            );

        self::assertFalse($result->wasRecentlyCreated);
        self::assertSame(1, $result->id);
        self::assertSame('baz', $result->val);
        self::assertSame('baz', (await $this->fresh('replicated', true))->val);
        self::assertSame(1, await $this->rows('replicated'));
    }

    public async function testUpdateOrCreateDoesNotUpdateRecordsOwnedByOtherParents(
    ): Awaitable<void> {
        await $this->open();
        await $this->seed(999, 'other');

        $result = await $this->children()
            ->updateOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'bar'),
            );

        self::assertTrue($result->wasRecentlyCreated);
        self::assertSame(
            'other',
            await Models\DbtCofChild::query($this->connection('default'))
                ->where(#parent_id, 999)
                ->value(#val),
        );
        self::assertSame('bar', (await $this->fresh())->val);
    }

    public async function testUpdateOrCreateMethodAcceptsValuesAndCreates(
    ): Awaitable<void> {
        await $this->open();
        $result = await $this->children()
            ->updateOrCreate(
                shape('parent_id' => 123, 'attr' => 'foo'),
                shape('val' => 'bar'),
            );

        self::assertTrue($result->wasRecentlyCreated);
        self::assertSame('bar', $result->val);
        self::assertSame('bar', (await $this->fresh())->val);
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_has_many_create_or_first_test(
): Awaitable<void> {
    await (new DatabaseEloquentHasManyCreateOrFirstTest())->run();
}
