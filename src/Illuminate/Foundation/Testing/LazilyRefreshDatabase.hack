namespace Illuminate\Foundation\Testing;

/**
 * Laravel's LazilyRefreshDatabase defers RefreshDatabase until the first
 * query or transaction, through the connection's beforeExecuting and
 * beforeStartingTransaction hooks. Refreshing is async here and those
 * hooks are synchronous, so the database is refreshed before each test,
 * as RefreshDatabase does; the trait is kept so test cases port as is.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait LazilyRefreshDatabase implements \HackCompat\Testing\RefreshesDatabase {
    require extends TestCase;
    use RefreshDatabase;
}
