namespace Hacklar\Test\Laravel\Foundation\Testing;

use namespace HH\Lib\C;
use type Hacklar\Sql;
use type Hacklar\Test\Laravel\Foundation\Testing\Fixtures\{
    ConsoleKernelSpy,
    QueryingConsoleKernelSpy,
};
use type Illuminate\Contracts\Console\Kernel as ConsoleKernelContract;
use type Illuminate\Database\{
    Connection,
    ConnectionDispatchedEvent,
    DatabaseManager,
};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Testing\{
    LazilyRefreshDatabase,
    RefreshDatabaseState,
};
use type Illuminate\Foundation\Testing\Attributes\WithoutMigrationEvents;

/**
 * Port of laravel/framework tests/Foundation/Testing/LazilyRefreshDatabaseTest.php.
 *
 * LazilyRefreshDatabase refreshes before each test here: the refresh and
 * the test transactions are async scopes around the test, which the
 * connection's synchronous beforeExecuting hook cannot start mid-test (see
 * the trait). So the spy kernel is installed when the application is
 * created, the second in-memory connection "testing2" is added to the
 * database manager there, and the cases check the refresh after their
 * query. The migrate:fresh options are command-line tokens (none by
 * default), as in RefreshDatabaseTest.hack.
 * testMigrationQueriesAreNotDispatchedToTheTestMethod is in its own class,
 * as #[WithoutMigrationEvents] applies to a test case here; its listener is
 * installed with the application, before the refresh, and the test checks
 * the migration's "select 2" did not reach it (the in-memory check's PRAGMA
 * query also reaches it, where Laravel reads configuration).
 *
 * Left out: testDatabaseIsNotRefreshedWithoutInteraction, which asserts the
 * deferral itself.
 */
final class LazilyRefreshDatabaseTest extends DatabaseApplicationTestCase {
    use LazilyRefreshDatabase;

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $app->get<DatabaseManager>()
            ->add('testing2', await SQLiteConnector::open(':memory:'), null);
        $app->instance<ConsoleKernelContract>(new ConsoleKernelSpy());
        return $app;
    }

    <<__Override>>
    protected function connectionsToTransact(): vec<?string> {
        return vec[null, 'testing2'];
    }

    <<__Override>>
    protected function setUp(): void {
        RefreshDatabaseState::$migrated = false;
    }

    <<__Override>>
    protected function tearDown(): void {
        RefreshDatabaseState::$migrated = false;
    }

    private function kernel(): ConsoleKernelSpy {
        return $this->app->get<ConsoleKernelContract>() as ConsoleKernelSpy;
    }

    public async function testDatabaseIsRefreshedOnInteraction(
    ): Awaitable<void> {
        await $this->getConnection()->select(Sql::raw('select 1'));

        self::assertSame(
            vec[tuple('migrate:fresh', vec[])],
            $this->kernel()->calls,
        );
    }

    public async function testNonDefaultConnectionTriggersRefresh(
    ): Awaitable<void> {
        await $this->getConnection('testing2')->select(Sql::raw('select 1'));

        self::assertSame(
            vec[tuple('migrate:fresh', vec[])],
            $this->kernel()->calls,
        );
    }
}

<<WithoutMigrationEvents>>
final class LazilyRefreshDatabaseMigrationEventsTest
    extends DatabaseApplicationTestCase {
    use LazilyRefreshDatabase;

    private vec<string> $queries = vec[];

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $database = $app->get<Connection>();
        $database->setEventDispatcher(
            new Dispatcher<ConnectionDispatchedEvent>(),
        );
        $this->queries = vec[];
        $database->listen($query ==> {
            $this->queries[] = $query->sql;
        });
        $app->instance<ConsoleKernelContract>(
            new QueryingConsoleKernelSpy($database),
        );
        return $app;
    }

    <<__Override>>
    protected function setUp(): void {
        RefreshDatabaseState::$migrated = false;
    }

    <<__Override>>
    protected function tearDown(): void {
        RefreshDatabaseState::$migrated = false;
    }

    public async function testMigrationQueriesAreNotDispatchedToTheTestMethod(
    ): Awaitable<void> {
        await $this->getConnection()->select(Sql::raw('select 1'));

        self::assertFalse(C\contains($this->queries, 'select 2'));
        self::assertSame('select 1', C\last($this->queries));
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_lazily_refresh_database_test(
): Awaitable<void> {
    await (new LazilyRefreshDatabaseTest())->run();
    await (new LazilyRefreshDatabaseMigrationEventsTest())->run();
}
