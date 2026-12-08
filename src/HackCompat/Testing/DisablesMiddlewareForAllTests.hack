namespace HackCompat\Testing;

/**
 * Laravel's setUpTraits() finds the WithoutMiddleware trait with class_uses_recursive().
 * Hack traits can implement interfaces, so the trait implements this one
 * and the test case checks for it instead.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Stands in for Laravel's class_uses_recursive probe; test traits implement it. */
interface DisablesMiddlewareForAllTests {
    public function disableMiddlewareForAllTests(): Awaitable<void>;
}
