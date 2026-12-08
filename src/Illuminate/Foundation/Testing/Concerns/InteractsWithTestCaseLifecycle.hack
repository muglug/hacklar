namespace Illuminate\Foundation\Testing\Concerns;

use namespace HH\Lib\Vec;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Testing\TestScope;
use type Illuminate\Testing\LoggedExceptionCollection;

/**
 * Laravel's test case lifecycle: creating and destroying the application
 * and setting up the testing traits. See Foundation\Testing\TestCase for
 * the Hack differences. Laravel's flushState() resets framework statics;
 * here the clock's test time is reset and the rest is per application.
 */
trait InteractsWithTestCaseLifecycle {
    require class \Illuminate\Foundation\Testing\TestCase;

    <<__LateInit>> protected Application $app;
    protected bool $hasApplication = false;
    protected vec<(function(): void)> $afterApplicationCreatedCallbacks =
        vec[];
    protected vec<(function(): mixed)> $beforeApplicationDestroyedCallbacks =
        vec[];
    protected ?\Throwable $callbackException = null;
    protected bool $setUpHasRun = false;
    private vec<TestScope> $testScopes = vec[];

    // Create the application and set up the testing traits.
    protected async function setUpTheTestEnvironment(): Awaitable<void> {
        if (!$this->hasApplication) await $this->refreshApplication();
        await $this->setUpTraits();
        foreach ($this->afterApplicationCreatedCallbacks as $callback)
            $callback();
        $this->setUpHasRun = true;
    }

    // Destroy the application after the test.
    protected async function tearDownTheTestEnvironment(): Awaitable<void> {
        if ($this->hasApplication) {
            await $this->callBeforeApplicationDestroyedCallbacks();
            await $this->disconnectDatabaseConnections();
            $this->hasApplication = false;
        }
        $this->setUpHasRun = false;
        $this->flushHttpState();
        $this->pendingSessionData = dict[];
        $this->pendingSessionFlush = false;
        $this->testSessionCookie = null;
        $this->actingAsCallback = null;
        $this->afterApplicationCreatedCallbacks = vec[];
        $this->beforeApplicationDestroyedCallbacks = vec[];
        $this->testScopes = vec[];
        $this->originalExceptionHandling = null;
        $exception = $this->callbackException;
        $this->callbackException = null;
        if ($exception is nonnull) throw $exception;
    }

    // Refresh the application instance.
    protected async function refreshApplication(): Awaitable<void> {
        $this->app = await $this->createApplication();
        $this->hasApplication = true;
        // As Laravel's FoundationServiceProvider does when running tests:
        // reported exceptions are collected for TestResponse.
        $exceptions = new LoggedExceptionCollection();
        $this->app->instance<LoggedExceptionCollection>($exceptions);
        $this->app->errors->reportUsing(($_, $e) ==> {
            $exceptions->push($e);
        });
    }

    // The application, once created.
    public function app(): Application {
        return $this->app;
    }

    // Set up the database and middleware traits the test case uses.
    protected async function setUpTraits(): Awaitable<void> {
        if ($this is \HackCompat\Testing\RefreshesDatabase)
            await $this->refreshDatabase();
        if ($this is \HackCompat\Testing\RunsDatabaseMigrations)
            await $this->runDatabaseMigrations();
        if ($this is \HackCompat\Testing\TruncatesDatabaseTables)
            await $this->truncateDatabaseTables();
        if ($this is \HackCompat\Testing\BeginsDatabaseTransaction)
            await $this->beginDatabaseTransaction();
        if ($this is \HackCompat\Testing\DisablesMiddlewareForAllTests)
            await $this->disableMiddlewareForAllTests();
    }

    // Run setUp(), the test and tearDown() inside the given scope, such as
    // a database transaction. Scopes registered first are outermost.
    public function wrapTestIn(TestScope $scope): void {
        $this->testScopes[] = $scope;
    }

    protected function runInTestScopes(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        $run = $test;
        foreach (Vec\reverse($this->testScopes) as $scope) {
            $inner = $run;
            $run = () ==> $scope($inner);
        }
        return $run();
    }

    // Close the application's database connections. They are not
    // reopened, so createApplication() should open them for each test.
    protected async function disconnectDatabaseConnections(): Awaitable<void> {
        if (!$this->app->bound<\Illuminate\Database\DatabaseManager>()) return;
        $manager = $this->app->get<\Illuminate\Database\DatabaseManager>();
        foreach (Vec\keys($manager->getConnections()) as $name)
            await $manager->disconnect($name);
    }

    // Register a callback to run after the application is created.
    public function afterApplicationCreated((function(): void) $callback): void {
        $this->afterApplicationCreatedCallbacks[] = $callback;
        if ($this->setUpHasRun) $callback();
    }

    // Register a callback to run before the application is destroyed. It
    // may return an awaitable, which is awaited.
    protected function beforeApplicationDestroyed(
        (function(): mixed) $callback,
    ): void {
        $this->beforeApplicationDestroyedCallbacks[] = $callback;
    }

    // Run the before-destroyed callbacks, keeping the first failure.
    protected async function callBeforeApplicationDestroyedCallbacks(
    ): Awaitable<void> {
        foreach ($this->beforeApplicationDestroyedCallbacks as $callback) {
            try {
                $result = $callback();
                if ($result is Awaitable<_>) await $result;
            } catch (\Throwable $e) {
                $this->callbackException ??= $e;
            }
        }
    }
}
