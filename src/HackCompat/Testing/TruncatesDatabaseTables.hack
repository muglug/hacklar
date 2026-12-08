namespace HackCompat\Testing;

/**
 * Laravel's setUpTraits() finds the DatabaseTruncation trait with class_uses_recursive().
 * Hack traits can implement interfaces, so the trait implements this one
 * and the test case checks for it instead.
 */
interface TruncatesDatabaseTables {
    public function truncateDatabaseTables(): Awaitable<void>;
}
