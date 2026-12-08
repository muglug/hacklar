namespace HackCompat\Testing;

use type Illuminate\Database\Connection;
use type Illuminate\Foundation\Testing\TestScope;

/**
 * The test scope that DatabaseTransactions and RefreshDatabase wrap each
 * test in: a transaction, without the connection's transaction events as
 * Laravel unsets the dispatcher around them, treated as the baseline for
 * after-commit callbacks and rolled back when the test ends.
 */
final abstract class TestTransaction {
    public static function scope(Connection $connection): TestScope {
        return async $test ==> {
            $dispatcher = $connection->getEventDispatcher();
            $connection->unsetEventDispatcher();
            try {
                await $connection->transaction(async $transaction ==> {
                    $transaction->treatAsTestBaseline();
                    if ($dispatcher is nonnull)
                        $connection->setEventDispatcher($dispatcher);
                    try {
                        await $test();
                    } finally {
                        $connection->unsetEventDispatcher();
                    }
                    throw new RollbackTestTransaction();
                });
            } catch (RollbackTestTransaction $_) {
            } finally {
                if ($dispatcher is nonnull)
                    $connection->setEventDispatcher($dispatcher);
            }
        };
    }
}
