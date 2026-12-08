namespace HackCompat\Testing;

/**
 * Laravel's setUpTraits() finds the DatabaseMigrations trait with class_uses_recursive().
 * Hack traits can implement interfaces, so the trait implements this one
 * and the test case checks for it instead.
 */
interface RunsDatabaseMigrations {
    public function runDatabaseMigrations(): Awaitable<void>;
}
