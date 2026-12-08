namespace Hacklar\Test\Laravel\Database;

use type HH\Lib\Ref;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\DatabaseTransactionsManager;

/**
 * Port of laravel/framework tests/Database/DatabaseTransactionsManagerTest.php.
 *
 * Callbacks are async closures, so commit(), rollback() and addCallback()
 * are awaited. The closures record into an HH\Lib\Ref, as Hack closures
 * capture by value rather than by reference. Records are kept in vecs, so
 * getPendingTransactions() and getCommittedTransactions() are indexed
 * directly instead of through a Collection.
 *
 * All cases are ported.
 */
final class DatabaseTransactionsManagerTest extends TestCase {
    public function testBeginningTransactions(): void {
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->begin('default', 2);
        $manager->begin('admin', 1);

        $pending = $manager->getPendingTransactions();
        self::assertCount(3, $pending);
        self::assertSame('default', $pending[0]->connection);
        self::assertSame(1, $pending[0]->level);
        self::assertSame('default', $pending[1]->connection);
        self::assertSame(2, $pending[1]->level);
        self::assertSame('admin', $pending[2]->connection);
        self::assertSame(1, $pending[2]->level);
    }

    public async function testRollingBackTransactions(): Awaitable<void> {
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->begin('default', 2);
        $manager->begin('admin', 1);
        await $manager->rollback('default', 1);

        $pending = $manager->getPendingTransactions();
        self::assertCount(2, $pending);
        self::assertSame('default', $pending[0]->connection);
        self::assertSame(1, $pending[0]->level);
        self::assertSame('admin', $pending[1]->connection);
        self::assertSame(1, $pending[1]->level);
    }

    public async function testRollingBackTransactionsAllTheWay(
    ): Awaitable<void> {
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->begin('default', 2);
        $manager->begin('admin', 1);
        await $manager->rollback('default', 0);

        $pending = $manager->getPendingTransactions();
        self::assertCount(1, $pending);
        self::assertSame('admin', $pending[0]->connection);
        self::assertSame(1, $pending[0]->level);
    }

    public async function testCommittingTransactions(): Awaitable<void> {
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->begin('default', 2);
        $manager->begin('admin', 1);
        $manager->begin('admin', 2);

        await $manager->commit('default', 2, 1);
        $executedTransactions = await $manager->commit('default', 1, 0);
        $executedAdminTransactions = await $manager->commit('admin', 2, 1);

        self::assertCount(1, $manager->getPendingTransactions());
        self::assertCount(2, $executedTransactions);
        self::assertCount(0, $executedAdminTransactions);
        self::assertSame(
            'admin',
            $manager->getCommittedTransactions()[0]->connection,
        );
        self::assertSame(2, $manager->getCommittedTransactions()[0]->level);
        self::assertSame(
            'admin',
            $manager->getPendingTransactions()[0]->connection,
        );
        self::assertSame(1, $manager->getPendingTransactions()[0]->level);
    }

    public async function testCallbacksAreAddedToTheCurrentTransaction(
    ): Awaitable<void> {
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        await $manager->addCallback(async () ==> {});
        $manager->begin('default', 2);
        $manager->begin('admin', 1);
        await $manager->addCallback(async () ==> {});

        $pending = $manager->getPendingTransactions();
        self::assertCount(1, $pending[0]->getCallbacks());
        self::assertCount(0, $pending[1]->getCallbacks());
        self::assertCount(1, $pending[2]->getCallbacks());
    }

    public async function testCallbacksRunInFifoOrder(): Awaitable<void> {
        $manager = new DatabaseTransactionsManager();
        $order = new Ref(vec<int>[]);
        $manager->begin('default', 1);
        await $manager->addCallback(async () ==> {
            $order->value[] = 1;
        });
        await $manager->addCallback(async () ==> {
            $order->value[] = 2;
        });
        await $manager->addCallback(async () ==> {
            $order->value[] = 3;
        });
        await $manager->commit('default', 1, 0);

        self::assertSame(vec[1, 2, 3], $order->value);
    }

    public async function testCommittingTransactionsExecutesCallbacks(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        await $manager->addCallback(async () ==> {
            $callbacks->value[] = tuple('default', 1);
        });
        $manager->begin('default', 2);
        await $manager->addCallback(async () ==> {
            $callbacks->value[] = tuple('default', 2);
        });
        $manager->begin('admin', 1);
        await $manager->commit('default', 2, 1);
        await $manager->commit('default', 1, 0);

        self::assertSame(
            vec[tuple('default', 2), tuple('default', 1)],
            $callbacks->value,
        );
    }

    public async function testCommittingExecutesOnlyCallbacksOfTheConnection(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        await $manager->addCallback(async () ==> {
            $callbacks->value[] = tuple('default', 1);
        });
        $manager->begin('default', 2);
        $manager->begin('admin', 1);
        await $manager->addCallback(async () ==> {
            $callbacks->value[] = tuple('admin', 1);
        });
        await $manager->commit('default', 2, 1);
        await $manager->commit('default', 1, 0);

        self::assertSame(vec[tuple('default', 1)], $callbacks->value);
    }

    public async function testCallbackIsExecutedIfNoTransactions(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        await $manager->addCallback(async () ==> {
            $callbacks->value[] = tuple('default', 1);
        });

        self::assertSame(vec[tuple('default', 1)], $callbacks->value);
    }

    public function testCallbacksForRollbackAreAddedToTheCurrentTransaction(
    ): void {
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->addCallbackForRollback(async () ==> {});
        $manager->begin('default', 2);
        $manager->begin('admin', 1);
        $manager->addCallbackForRollback(async () ==> {});

        $pending = $manager->getPendingTransactions();
        self::assertCount(1, $pending[0]->getCallbacksForRollback());
        self::assertCount(0, $pending[1]->getCallbacksForRollback());
        self::assertCount(1, $pending[2]->getCallbacksForRollback());
    }

    public async function testRollbackTransactionsExecutesCallbacks(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 1);
        });
        $manager->begin('default', 2);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 2);
        });
        $manager->begin('admin', 1);
        await $manager->rollback('default', 1);
        await $manager->rollback('default', 0);

        self::assertSame(
            vec[tuple('default', 2), tuple('default', 1)],
            $callbacks->value,
        );
    }

    public async function testRollbackExecutesCallbacksForCommittedSavepointsWhenOuterRollsBack(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 1);
        });
        $manager->begin('default', 2);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 2);
        });
        await $manager->commit('default', 2, 1);
        await $manager->rollback('default', 0);

        self::assertSame(
            vec[tuple('default', 2), tuple('default', 1)],
            $callbacks->value,
        );
    }

    public async function testRollbackExecutesCallbacksInDeepestFirstOrderAcrossCommittedAndOpenBranches(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 1);
        });
        $manager->begin('default', 2);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('committed', 2);
        });
        await $manager->commit('default', 2, 1);
        $manager->begin('default', 2);
        $manager->begin('default', 3);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('open', 3);
        });
        await $manager->rollback('default', 0);

        self::assertSame(
            vec[tuple('open', 3), tuple('committed', 2), tuple('default', 1)],
            $callbacks->value,
        );
    }

    public async function testRollbackExecutesCallbacksInDeepestFirstOrderAcrossCommittedBranches(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->begin('default', 2);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('first', 2);
        });
        await $manager->commit('default', 2, 1);
        $manager->begin('default', 2);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('second', 2);
        });
        $manager->begin('default', 3);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('second', 3);
        });
        await $manager->commit('default', 3, 2);
        await $manager->commit('default', 2, 1);
        await $manager->rollback('default', 0);

        self::assertSame(
            vec[tuple('second', 3), tuple('first', 2), tuple('second', 2)],
            $callbacks->value,
        );
    }

    public async function testPartialRollbackExecutesCallbacksForCommittedDescendantSavepoints(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->begin('default', 2);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 2);
        });
        $manager->begin('default', 3);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 3);
        });
        await $manager->commit('default', 3, 2);
        await $manager->rollback('default', 1);

        self::assertSame(
            vec[tuple('default', 3), tuple('default', 2)],
            $callbacks->value,
        );
    }

    public async function testRollbackExecutesOnlyCallbacksOfTheConnection(
    ): Awaitable<void> {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 1);
        });
        $manager->begin('default', 2);
        $manager->begin('admin', 1);
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('admin', 1);
        });
        await $manager->rollback('default', 1);
        await $manager->rollback('default', 0);

        self::assertSame(vec[tuple('default', 1)], $callbacks->value);
    }

    public function testCallbackForRollbackIsNotExecutedIfNoTransactions(
    ): void {
        $callbacks = new Ref(vec<(string, int)>[]);
        $manager = new DatabaseTransactionsManager();
        $manager->addCallbackForRollback(async () ==> {
            $callbacks->value[] = tuple('default', 1);
        });

        self::assertCount(0, $callbacks->value);
    }

    public function testStageTransactions(): void {
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->begin('admin', 1);

        $pending = $manager->getPendingTransactions();
        self::assertCount(2, $pending);
        self::assertSame(1, $pending[0]->level);
        self::assertSame('default', $pending[0]->connection);
        self::assertSame(1, $pending[1]->level);
        self::assertSame('admin', $pending[1]->connection);

        $manager->stageTransactions('default', 1);
        self::assertCount(1, $manager->getPendingTransactions());
        self::assertCount(1, $manager->getCommittedTransactions());
        self::assertSame(
            'default',
            $manager->getCommittedTransactions()[0]->connection,
        );

        $manager->stageTransactions('admin', 1);
        self::assertCount(0, $manager->getPendingTransactions());
        self::assertCount(2, $manager->getCommittedTransactions());
        self::assertSame(
            'admin',
            $manager->getCommittedTransactions()[1]->connection,
        );
    }

    public function testStageTransactionsOnlyStagesTheTransactionsAtOrAboveTheGivenLevel(
    ): void {
        $manager = new DatabaseTransactionsManager();
        $manager->begin('default', 1);
        $manager->begin('default', 2);
        $manager->begin('default', 3);
        $manager->stageTransactions('default', 2);

        self::assertCount(1, $manager->getPendingTransactions());
        self::assertCount(2, $manager->getCommittedTransactions());
    }
}

<<__EntryPoint>>
async function database_transactions_manager_test(): Awaitable<void> {
    await (new DatabaseTransactionsManagerTest())->run();
}
