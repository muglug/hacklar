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
 *
 * Left out: the assertion cases (covered by the database testing ports
 * under Foundation/Testing), the model forms of the assertions and of
 * getTable(), and castAsJson().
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

<<__EntryPoint>>
async function laravel_foundation_interacts_with_database_test(
): Awaitable<void> {
    await (new FoundationInteractsWithDatabaseTest())->run();
}
