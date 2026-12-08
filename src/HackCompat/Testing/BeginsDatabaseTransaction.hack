namespace HackCompat\Testing;

/**
 * Laravel's setUpTraits() finds the DatabaseTransactions trait with class_uses_recursive().
 * Hack traits can implement interfaces, so the trait implements this one
 * and the test case checks for it instead.
 */
interface BeginsDatabaseTransaction {
    public function beginDatabaseTransaction(): Awaitable<void>;
}
