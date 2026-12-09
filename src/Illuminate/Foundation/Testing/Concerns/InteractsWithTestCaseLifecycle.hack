namespace Illuminate\Foundation\Testing\Concerns;

use namespace HH\Lib\Vec;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Testing\TestScope;
use type Illuminate\Testing\LoggedExceptionCollection;

/**
 * Laravel's test case lifecycle: creating and destroying the application
 * and setting up the testing traits. See Foundation\Testing\TestCase for
 * the Hack differences. Laravel's flushState() resets framework statics;
 * here most state is per application, and flushState() resets the
 * statics this port keeps (form request and console bootstrapper state).
 */
trait InteractsWithTestCaseLifecycle {
    require extends \HackCompat\Testing\TestCase;

    // The application for the current test.
    <<__LateInit>> protected Application $app;
    protected bool $hasApplication = false;
    protected vec<(function(): void)> $afterApplicationCreatedCallbacks = vec[];
    protected vec<(function(): Awaitable<mixed>)>
        $beforeApplicationDestroyedCallbacks = vec[];
    protected ?\Throwable $callbackException = null;
    protected bool $setUpHasRun = false;
    private vec<TestScope> $testScopes = vec[];

    // Creates the application for one test.
    abstract public function createApplication(): Awaitable<Application>;

    // Provided by the sibling concerns.
    abstract protected function flushHttpState(): void;
    abstract protected function flushSessionState(): void;
    abstract public function actingAsGuest(): this;
    abstract protected function flushExceptionHandlingState(): void;

    // Create the application and set up the testing traits.
    protected async function setUpTheTestEnvironment(): Awaitable<void> {
        \Illuminate\Support\Facades\Facade::clearResolvedInstances();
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
        $this->flushSessionState();
        $this->actingAsGuest();
        $this->afterApplicationCreatedCallbacks = vec[];
        $this->beforeApplicationDestroyedCallbacks = vec[];
        $this->testScopes = vec[];
        $this->flushExceptionHandlingState();
        $this->flushState();
        $exception = $this->callbackException;
        $this->callbackException = null;
        if ($exception is nonnull) throw $exception;
    }

    // Reset the framework statics a test may have changed.
    protected function flushState(): void {
        \Illuminate\Foundation\Http\FormRequest::flushState();
        \Illuminate\Console\Application::forgetBootstrappers();
    }

    // Refresh the application instance.
    protected async function refreshApplication(): Awaitable<void> {
        $this->app = await $this->createApplication();
        $this->hasApplication = true;
        // Laravel's RegisterFacades bootstrapper runs when the testing
        // application boots.
        \Illuminate\Support\Facades\Facade::setFacadeApplication($this->app);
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
        foreach (
            (new \ReflectionClass(static::class))->getMethods() as $method
        ) {
            $name = $method->getName();
            if (
                $method->getAttributeClass(
                    \Illuminate\Foundation\Testing\Attributes\SetUp::class,
                ) is nonnull
            ) {
                $result = $this->callMethodByName($name);
                if ($result is Awaitable<_>) await $result;
            }
            if (
                $method->getAttributeClass(
                    \Illuminate\Foundation\Testing\Attributes\TearDown::class,
                ) is nonnull
            )
                $this->beforeApplicationDestroyed(async () ==> {
                    $result = $this->callMethodByName($name);
                    if ($result is Awaitable<_>) await $result;
                });
        }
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
    public function afterApplicationCreated(
        (function(): void) $callback,
    ): void {
        $this->afterApplicationCreatedCallbacks[] = $callback;
        if ($this->setUpHasRun) $callback();
    }

    // Register a callback to run before the application is destroyed. The
    // callbacks are async, as tearing down usually queries or runs commands.
    protected function beforeApplicationDestroyed(
        (function(): Awaitable<mixed>) $callback,
    ): void {
        $this->beforeApplicationDestroyedCallbacks[] = $callback;
    }

    // Run the before-destroyed callbacks, keeping the first failure.
    protected async function callBeforeApplicationDestroyedCallbacks(
    ): Awaitable<void> {
        foreach ($this->beforeApplicationDestroyedCallbacks as $callback) {
            try {
                await $callback();
            } catch (\Throwable $e) {
                $this->callbackException ??= $e;
            }
        }
    }
}
