namespace Hacklar\Test\Laravel\Foundation;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\Foundation\Testing\DatabaseApplicationTestCase;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of cases from laravel/framework
 * tests/Foundation/FoundationInteractsWithDatabaseTest.php.
 *
 * Hack differences:
 * - The expectsDatabaseQueryCount() cases run small test cases over the
 *   in-memory SQLite application and read the failure run() reports; the
 *   queries are real statements rather than pretended ones.
 * - getTable(), getTableConnection() and getDeletedAtColumn() take table
 *   names; the model forms are not ported.
 * - assertModelExists() and assertModelMissing() run over the relation
 *   fixture RelUser (ProductStub upstream) in the in-memory application.
 *
 * - The table assertion cases run over real products and orders tables in
 *   the in-memory application, rather than a mocked query builder; several
 *   tables or rows are checked with a loop.
 *
 * Left out:
 * - Model classes, model instances and model class strings in place of a
 *   table name (a model cannot be built from its class name):
 *   testAssertDatabaseHasSupportsModelClass,
 *   testAssertDatabaseHasConstrainsToModel,
 *   testAssertDatabaseMissingSupportsModelClass,
 *   testAssertDatabaseMissingConstrainsToModel,
 *   testAssertDatabaseCountSupportModels, testAssertSoftDeletedSupportModelStrings,
 *   testAssertSoftDeletedInDatabaseDoesNotFindModelResults,
 *   testAssertSoftDeletedInDatabaseDoesNotFindModelWithCustomColumnResults,
 *   testAssertSoftDeletedInDatabaseDoesNotFindModePassedViaFcnWithCustomColumnResults,
 *   testAssertNotSoftDeletedSupportModelStrings,
 *   testAssertNotSoftDeletedInDatabaseDoesNotFindModelResults,
 *   testAssertNotSoftDeletedInDatabaseDoesNotFindModelWithCustomColumnResults,
 *   testAssertNotSoftDeletedInDatabaseDoesNotFindModelPassedViaFcnWithCustomColumnResults,
 *   testGetTableConnectionNameFromModel,
 *   testGetTableCustomizedDeletedAtColumnName (the table-name forms are in
 *   testGetTableNames).
 * - testAssertExistsPassesWhenFindsResults is
 *   testAssertModelExistsPassesWhenFindsResults here.
 * - castAsJson() (the query builder takes typed values).
 */
final class FoundationInteractsWithDatabaseTest extends TestCase {
    public async function testExpectsDatabaseQueryCount(): Awaitable<void> {
        await (new FoundationExpectsNoQueriesCase())->run();

        $failure = null;
        try {
            await (new FoundationExpectsThreeQueriesCase())->run();
        } catch (\RuntimeException $e) {
            $failure = $e->getMessage();
        }
        self::assertTrue(
            Str\contains(
                $failure ?? '',
                'Expected 3 database queries on the [',
            ) &&
                Str\contains($failure ?? '', '] connection. 4 occurred.'),
        );
    }

    public async function testGetTableNames(): Awaitable<void> {
        await (new FoundationTableNamesCase())->run();
    }

    public async function testModelAssertions(): Awaitable<void> {
        await (new FoundationModelAssertionsCase())->run();
    }

    public async function testTableAssertions(): Awaitable<void> {
        await (new FoundationTableAssertionsCase())->run();
    }
}

final class FoundationModelAssertionsCase extends DatabaseApplicationTestCase {
    <<__Override>>
    protected function migrations(): vec<\HackCompat\Migration> {
        return vec[shape(
            'id' => '2024_01_01_000000_create_rel_users_table',
            'statements' => vec[\Hacklar\Sql::raw(
                'CREATE TABLE rel_users (id INTEGER PRIMARY KEY, email VARCHAR(100) NOT NULL, country_id INTEGER NOT NULL, position_id INTEGER NOT NULL)',
            )],
            'down' => vec[\Hacklar\Sql::raw('DROP TABLE rel_users')],
        )];
    }

    public async function testAssertModelExistsPassesWhenFindsResults(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        $db = $this->getConnection();
        await \App\Models\RelUser::create(self::user(), $db);

        await $this->assertModelExists(
            new \App\Models\RelUser($db, self::user()),
        );
    }

    public async function testAssertModelExistsFailsWhenDoesNotFindModelResults(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        $db = $this->getConnection();

        await self::assertThrowsAsync(
            \HackCompat\Testing\AssertionFailedError::class,
            () ==> $this->assertModelExists(
                new \App\Models\RelUser($db, self::user()),
            ),
        );
    }

    public async function testAssertModelMissingPassesWhenDoesNotFindModelResults(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();

        await $this->assertModelMissing(
            new \App\Models\RelUser($this->getConnection(), self::user()),
        );
    }

    public async function testAssertModelMissingFailsWhenFindsModelResults(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        $db = $this->getConnection();
        await \App\Models\RelUser::create(self::user(), $db);

        await self::assertThrowsAsync(
            \HackCompat\Testing\AssertionFailedError::class,
            () ==> $this->assertModelMissing(
                new \App\Models\RelUser($db, self::user()),
            ),
        );
    }

    private static function user(): \App\Models\RelUserInsert {
        return shape(
            'id' => 1,
            'email' => 'taylor@laravel.com',
            'country_id' => 0,
            'position_id' => 0,
        );
    }
}

final class FoundationExpectsNoQueriesCase extends DatabaseApplicationTestCase {
    public function testExpectsDatabaseQueryCount(): void {
        $this->expectsDatabaseQueryCount(0);
    }
}

final class FoundationExpectsThreeQueriesCase
    extends DatabaseApplicationTestCase {
    public async function testExpectsDatabaseQueryCount(): Awaitable<void> {
        $this->expectsDatabaseQueryCount(3);
        for ($i = 0; $i < 4; $i++)
            await $this->getConnection()
                ->statement(\Hacklar\Sql::raw('SELECT 1'));
    }
}

final class FoundationTableNamesCase extends DatabaseApplicationTestCase {
    public function testGetTableNameFromModel(): void {
        self::assertSame('products', $this->getTable('products'));
        self::assertNull($this->getTableConnection('products'));
        self::assertSame('deleted_at', $this->getDeletedAtColumn('products'));
        self::assertSame(
            'trashed_at',
            $this->getDeletedAtColumn('products', 'trashed_at'),
        );
        self::assertFalse($this->isSoftDeletableModel('products'));
    }
}

final class FoundationTableAssertionsCase extends DatabaseApplicationTestCase {
    <<__Override>>
    protected function migrations(): vec<\HackCompat\Migration> {
        return vec[shape(
            'id' => '2024_01_01_000000_create_products_and_orders_tables',
            'statements' => vec[
                \Hacklar\Sql::raw(
                    'CREATE TABLE products (id INTEGER PRIMARY KEY, title VARCHAR(100), name VARCHAR(100), deleted_at VARCHAR(30), removed_at VARCHAR(30))',
                ),
                \Hacklar\Sql::raw(
                    'CREATE TABLE orders (id INTEGER PRIMARY KEY, title VARCHAR(100), name VARCHAR(100), deleted_at VARCHAR(30), removed_at VARCHAR(30))',
                ),
            ],
            'down' => vec[
                \Hacklar\Sql::raw('DROP TABLE products'),
                \Hacklar\Sql::raw('DROP TABLE orders'),
            ],
        )];
    }

    private static function data(): dict<string, \HackCompat\Scalar> {
        return dict['title' => 'Spark', 'name' => 'Laravel'];
    }

    private async function insert(
        string $table,
        string $title,
        string $name,
        int $times = 1,
        string $deletedColumn = 'deleted_at',
        ?string $deletedAt = null,
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        for ($i = 0; $i < $times; $i++)
            await $this->getConnection()->statement(
                \Hacklar\Sql::raw('INSERT INTO ')
                    ->then(\Hacklar\Sql::identifier($table))
                    ->then(\Hacklar\Sql::raw(' (title, name, '))
                    ->then(\Hacklar\Sql::identifier($deletedColumn))
                    ->then(\Hacklar\Sql::raw(') VALUES ('))
                    ->then(\Hacklar\Sql::value($title))
                    ->then(\Hacklar\Sql::raw(', '))
                    ->then(\Hacklar\Sql::value($name))
                    ->then(\Hacklar\Sql::raw(', '))
                    ->then(\Hacklar\Sql::value($deletedAt))
                    ->then(\Hacklar\Sql::raw(')')),
            );
    }

    private static async function failure(
        (function(): Awaitable<mixed>) $assertion,
    ): Awaitable<string> {
        try {
            await $assertion();
        } catch (\HackCompat\Testing\AssertionFailedError $e) {
            return $e->getMessage();
        }
        self::fail('The assertion passed.');
    }

    public async function testSeeInDatabaseFindsResults(): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        await $this->assertDatabaseHas('products', self::data());
    }

    public async function testAssertDatabaseSupportsArrays(): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        await $this->insert('products', 'Forge', 'Laravel');
        foreach (vec['Spark', 'Forge'] as $title)
            await $this->assertDatabaseHas(
                'products',
                dict['title' => $title, 'name' => 'Laravel'],
            );
    }

    public async function testSeeInDatabaseDoesNotFindResults(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        self::assertStringContainsString(
            'The table is empty.',
            await self::failure(
                () ==> $this->assertDatabaseHas('products', self::data()),
            ),
        );
    }

    public async function testSeeInDatabaseFindsNotMatchingResults(
    ): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Forge');
        self::assertStringContainsString(
            'Found similar results: ',
            await self::failure(
                () ==> $this->assertDatabaseHas('products', self::data()),
            ),
        );
    }

    public async function testSeeInDatabaseFindsManyNotMatchingResults(
    ): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Forge', 5);
        self::assertStringContainsString(
            ' and 2 others.',
            await self::failure(
                () ==> $this->assertDatabaseHas('products', self::data()),
            ),
        );
    }

    public async function testAssertDatabaseMissingSupportsArrays(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        foreach (vec['Spark', 'Forge'] as $title)
            await $this->assertDatabaseMissing(
                'products',
                dict['title' => $title, 'name' => 'Laravel'],
            );
    }

    public async function testDontSeeInDatabaseDoesNotFindResults(
    ): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Forge');
        await $this->assertDatabaseMissing('products', self::data());
    }

    public async function testDontSeeInDatabaseFindsResults(): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        await self::failure(
            () ==> $this->assertDatabaseMissing('products', self::data()),
        );
    }

    public async function testAssertDatabaseMissingPassesWhenDoesNotFindResults(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        await $this->assertDatabaseMissing('products', self::data());
    }

    public async function testAssertDatabaseMissingFailsWhenFindsResults(
    ): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        await self::failure(
            () ==> $this->assertDatabaseMissing('products', self::data()),
        );
    }

    public async function testAssertTableEntriesCount(): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        await $this->assertDatabaseCount('products', 1);
    }

    public async function testAssertDatabaseCountSupportsArraysOfTablesAndCounts(
    ): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        await $this->insert('products', 'Forge', 'Laravel');
        await $this->insert('orders', 'Order', 'Order', 5);
        foreach (dict['products' => 2, 'orders' => 5] as $table => $count)
            await $this->assertDatabaseCount($table, $count);
    }

    public async function testAssertDatabaseEmpty(): Awaitable<void> {
        await $this->artisan('migrate')->run();
        await $this->assertDatabaseEmpty('products');
    }

    public async function testAssertDatabaseEmptySupportsArrays(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        foreach (vec['products', 'orders'] as $table)
            await $this->assertDatabaseEmpty($table);
    }

    public async function testAssertTableEntriesCountWrong(): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        self::assertStringContainsString(
            'Failed asserting that table [products] matches expected entries count of 3. Entries found: 1.',
            await self::failure(
                () ==> $this->assertDatabaseCount('products', 3),
            ),
        );
    }

    public async function testAssertSoftDeletedInDatabaseFindsResults(
    ): Awaitable<void> {
        await $this->insert(
            'products',
            'Spark',
            'Laravel',
            1,
            'deleted_at',
            '2024-01-01',
        );
        await $this->assertSoftDeleted('products', self::data());
    }

    public async function testAssertSoftDeletedSupportsArrays(
    ): Awaitable<void> {
        await $this->insert(
            'products',
            'Spark',
            'Laravel',
            1,
            'deleted_at',
            '2024-01-01',
        );
        await $this->insert(
            'products',
            'Forge',
            'Laravel',
            1,
            'deleted_at',
            '2024-01-01',
        );
        foreach (vec['Spark', 'Forge'] as $title)
            await $this->assertSoftDeleted(
                'products',
                dict['title' => $title, 'name' => 'Laravel'],
            );
    }

    public async function testAssertNotSoftDeletedSupportsArrays(
    ): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        await $this->insert('products', 'Forge', 'Laravel');
        foreach (vec['Spark', 'Forge'] as $title)
            await $this->assertNotSoftDeleted(
                'products',
                dict['title' => $title, 'name' => 'Laravel'],
            );
    }

    public async function testAssertSoftDeletedTableSupportsIterablesWithCustomDeletedAtColumn(
    ): Awaitable<void> {
        await $this->insert(
            'products',
            'Spark',
            'Laravel',
            1,
            'removed_at',
            '2024-01-01',
        );
        await $this->insert(
            'orders',
            'Spark',
            'Laravel',
            1,
            'removed_at',
            '2024-01-01',
        );
        foreach (vec['products', 'orders'] as $table)
            await $this->assertSoftDeleted(
                $table,
                self::data(),
                null,
                'removed_at',
            );
    }

    public async function testAssertNotSoftDeletedTableSupportsIterablesWithCustomDeletedAtColumn(
    ): Awaitable<void> {
        await $this->insert(
            'products',
            'Spark',
            'Laravel',
            1,
            'deleted_at',
            '2024-01-01',
        );
        await $this->insert(
            'orders',
            'Spark',
            'Laravel',
            1,
            'deleted_at',
            '2024-01-01',
        );
        foreach (vec['products', 'orders'] as $table)
            await $this->assertNotSoftDeleted(
                $table,
                self::data(),
                null,
                'removed_at',
            );
    }

    public async function testAssertSoftDeletedInDatabaseDoesNotFindResults(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        self::assertStringContainsString(
            'The table is empty.',
            await self::failure(
                () ==> $this->assertSoftDeleted('products', self::data()),
            ),
        );
    }

    public async function testAssertNotSoftDeletedInDatabaseFindsResults(
    ): Awaitable<void> {
        await $this->insert('products', 'Spark', 'Laravel');
        await $this->assertNotSoftDeleted('products', self::data());
    }

    public async function testAssertNotSoftDeletedOnlyFindsMatchingModels(
    ): Awaitable<void> {
        await $this->insert(
            'products',
            'Spark',
            'Laravel',
            1,
            'deleted_at',
            '2024-01-01',
        );
        self::assertStringContainsString(
            'Failed asserting that any existing row',
            await self::failure(
                () ==> $this->assertNotSoftDeleted('products', self::data()),
            ),
        );
    }

    public async function testAssertNotSoftDeletedInDatabaseDoesNotFindResults(
    ): Awaitable<void> {
        await $this->artisan('migrate')->run();
        self::assertStringContainsString(
            'The table is empty.',
            await self::failure(
                () ==> $this->assertNotSoftDeleted('products', self::data()),
            ),
        );
    }
}

<<__EntryPoint>>
async function laravel_foundation_interacts_with_database_test(
): Awaitable<void> {
    await (new FoundationInteractsWithDatabaseTest())->run();
}
