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
 * Left out: the other assertion cases (covered by the database testing
 * ports under Foundation/Testing), the model forms of the other assertions
 * and of getTable(), and castAsJson().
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
        await \App\Models\RelUser::create($db, self::user());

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
        await \App\Models\RelUser::create($db, self::user());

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

<<__EntryPoint>>
async function laravel_foundation_interacts_with_database_test(
): Awaitable<void> {
    await (new FoundationInteractsWithDatabaseTest())->run();
}
