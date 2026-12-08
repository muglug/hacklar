namespace Illuminate\Foundation\Testing;

use type Illuminate\Foundation\Application;

// Runs the rest of the test inside a scope, such as a database transaction.
type TestScope = (function(
    (function(): Awaitable<void>),
): Awaitable<void>);

/**
 * Laravel's application test case. Hack differences:
 * - createApplication() is async and returns the application, as building
 *   one usually opens a database connection.
 * - The application is created and the database traits are set up before
 *   setUp() runs, rather than in parent::setUp(); tearDown() runs before
 *   the application is destroyed. setUp() and tearDown() stay synchronous.
 * - The database traits are found through the interfaces they implement
 *   (HackCompat\Testing\RefreshesDatabase and its siblings), not
 *   class_uses_recursive(). setUp<Trait>/tearDown<Trait> methods and the
 *   SetUp/TearDown attributes are not discovered; register callbacks with
 *   afterApplicationCreated() and beforeApplicationDestroyed() instead.
 * - A database transaction cannot outlive its callback here, so
 *   DatabaseTransactions and RefreshDatabase run setUp(), the test and
 *   tearDown() inside one (see wrapTestIn()).
 * - Mockery, WithFaker, parallel testing, deprecation handling and the
 *   cached config/routes traits are not ported.
 */
abstract class TestCase extends \HackCompat\Testing\TestCase {
    use Concerns\InteractsWithContainer;
    use Concerns\MakesHttpRequests;
    use Concerns\InteractsWithAuthentication;
    use Concerns\InteractsWithConsole;
    use Concerns\InteractsWithDatabase;
    use Concerns\InteractsWithExceptionHandling;
    use Concerns\InteractsWithSession;
    use Concerns\InteractsWithTime;
    use Concerns\InteractsWithTestCaseLifecycle;
    use Concerns\InteractsWithViews;

    // Creates the application for one test.
    abstract public function createApplication(): Awaitable<Application>;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        try {
            await $this->setUpTheTestEnvironment();
            await $this->runInTestScopes(async () ==> {
                try {
                    $this->setUp();
                    await $test();
                } finally {
                    $this->tearDown();
                }
            });
        } finally {
            await $this->tearDownTheTestEnvironment();
        }
    }
}
