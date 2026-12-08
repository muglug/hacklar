namespace Hacklar\Test\Laravel\Foundation\Testing;

use type HackCompat\Testing\AssertionFailedError;
use type Illuminate\Foundation\Testing\DatabaseTransactions;

/**
 * Port of laravel/framework
 * tests/Foundation/Testing/DatabaseTransactionsManagerTest.php.
 *
 * Laravel's testing DatabaseTransactionsManager is not ported: there is no
 * transactions manager to swap. Its behaviour, that the test's own
 * transaction is the baseline so after-commit callbacks run when the
 * first transaction inside the test commits, is the test transaction's
 * (HackCompat\Testing\TestTransaction). Each case drives that through
 * DatabaseTransactions and real transactions: begin/commit become nested
 * transaction() calls. The database assertions run against the same
 * transaction.
 *
 * Left out:
 * - testItIgnoresTheBaseTransactionForCallbackApplicableTransactions,
 *   testCommittingDoesNotRemoveTheBasePendingTransaction,
 *   testSkipsTheNumberOfConnectionsTransacting: they inspect the
 *   manager's pending-transaction list, which does not exist here.
 */
final class DatabaseTransactionsManagerTest
    extends DatabaseApplicationTestCase {
    use DatabaseTransactions;

    <<__Override>>
    protected function migrations(): vec<\HackCompat\Migration> {
        return vec[];
    }

    public async function testItExecutesCallbacksImmediatelyIfThereIsOnlyOneTransaction(
    ): Awaitable<void> {
        $testObject = new TestingDatabaseTransactionsManagerTestObject();
        await $this->getConnection()->afterCommit(async () ==> {
            $testObject->handle();
        });
        self::assertTrue($testObject->ran);
        self::assertEquals(1, $testObject->runs);
    }

    public async function testItExecutesCallbacksForTheSecondTransaction(
    ): Awaitable<void> {
        $testObject = new TestingDatabaseTransactionsManagerTestObject();
        $connection = $this->getConnection();
        await $connection->transaction(async $tx ==> {
            $tx->afterCommit(async () ==> {
                $testObject->handle();
            });
            self::assertFalse($testObject->ran);
        });
        self::assertTrue($testObject->ran);
        self::assertEquals(1, $testObject->runs);
    }

    public async function testItExecutesTransactionCallbacksAtLevelOne(
    ): Awaitable<void> {
        $testObject = new TestingDatabaseTransactionsManagerTestObject();
        $connection = $this->getConnection();
        self::assertSame(1, $connection->transactionLevel());
        await $connection->transaction(async $_ ==> {
            await $connection->transaction(async $inner ==> {
                self::assertSame(3, $connection->transactionLevel());
                $inner->afterCommit(async () ==> {
                    $testObject->handle();
                });
            });
            self::assertFalse($testObject->ran);
        });
        self::assertTrue($testObject->ran);
    }

    public async function testRolledBackTransactionsDropTheirCallbacks(
    ): Awaitable<void> {
        $testObject = new TestingDatabaseTransactionsManagerTestObject();
        $connection = $this->getConnection();
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> $connection->transaction(async $tx ==> {
                $tx->afterCommit(async () ==> {
                    $testObject->handle();
                });
                throw new \RuntimeException('rolled back');
            }),
        );
        self::assertFalse($testObject->ran);
    }

    public async function testDatabaseAssertionsSeeTheTestTransaction(
    ): Awaitable<void> {
        $connection = $this->getConnection();
        await $connection->statement(\Hacklar\Sql::raw(
            'CREATE TABLE posts (id INTEGER PRIMARY KEY, title VARCHAR(50), deleted_at VARCHAR(30) NULL)',
        ));
        await $connection->statement(\Hacklar\Sql::raw(
            "INSERT INTO posts (id, title, deleted_at) VALUES (1, 'Hello', NULL), (2, 'Gone', '2024-01-01')",
        ));
        await $this->assertDatabaseHas('posts', dict['title' => 'Hello']);
        await $this->assertDatabaseMissing('posts', dict['title' => 'Missing']);
        await $this->assertDatabaseCount('posts', 2);
        await $this->assertSoftDeleted('posts', dict['title' => 'Gone']);
        await $this->assertNotSoftDeleted('posts', dict['title' => 'Hello']);
        await $this->assertFailureContains(
            () ==>
                $this->assertDatabaseHas('posts', dict['title' => 'Missing']),
            "Failed asserting that a row in the table [posts] matches the attributes {\n    \"title\": \"Missing\"\n}.\n\nFound: [",
        );
        await $this->assertFailureContains(
            () ==> $this->assertDatabaseCount('posts', 3),
            'Failed asserting that table [posts] matches expected entries count of 3. Entries found: 2.',
        );
    }

    private async function assertFailureContains(
        (function(): Awaitable<mixed>) $assertion,
        string $message,
    ): Awaitable<void> {
        try {
            await $assertion();
        } catch (AssertionFailedError $e) {
            self::assertStringContainsString($message, $e->getMessage());
            return;
        }
        self::fail('The assertion did not fail.');
    }
}

final class TestingDatabaseTransactionsManagerTestObject {
    public bool $ran = false;
    public int $runs = 0;

    public function handle(): void {
        $this->ran = true;
        $this->runs++;
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_database_transactions_manager_test(
): Awaitable<void> {
    await (new DatabaseTransactionsManagerTest())->run();
}
