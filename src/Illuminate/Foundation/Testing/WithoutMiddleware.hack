namespace Illuminate\Foundation\Testing;

// Laravel's WithoutMiddleware: disable middleware for every test.
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait WithoutMiddleware
    implements \HackCompat\Testing\DisablesMiddlewareForAllTests {
    require extends TestCase;

    // Prevent all middleware from being executed for this test class.
    public async function disableMiddlewareForAllTests(): Awaitable<void> {
        $this->withoutMiddleware();
    }
}
