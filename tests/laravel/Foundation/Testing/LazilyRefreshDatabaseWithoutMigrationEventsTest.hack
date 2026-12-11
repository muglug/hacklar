namespace Hacklar\Test\Laravel\Foundation\Testing;

use type Hacklar\Test\Laravel\Foundation\Testing\Fixtures\QueryingConsoleKernelSpy
;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernelContract;
use type Illuminate\Database\{Connection, ConnectionDispatchedEvent};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Testing\{
    LazilyRefreshDatabase,
    RefreshDatabaseState,
};
use type Illuminate\Foundation\Testing\Attributes\WithoutMigrationEvents;

/**
 * Port of laravel/framework
 * tests/Foundation/Testing/LazilyRefreshDatabaseWithoutMigrationEventsTest.php.
 *
 * LazilyRefreshDatabase refreshes before each test here (see the trait),
 * so the spy kernel and the query listener are installed when the
 * application is created, and the listener records the queries of the
 * refresh too. The migration's "select 2" must not reach it; the listener
 * also sees the in-memory check's PRAGMA query, which Laravel reads from
 * configuration, so the test checks for "select 2" and "select 1" rather
 * than the exact list.
 */
<<WithoutMigrationEvents>>
final class LazilyRefreshDatabaseWithoutMigrationEventsTest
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

    public async function testMigrationQueriesAreNotDispatchedToTheTest(
    ): Awaitable<void> {
        $kernel = $this->app->get<ConsoleKernelContract>()
            as QueryingConsoleKernelSpy;
        self::assertSame(vec[tuple('migrate:fresh', vec[])], $kernel->calls);

        await $this->getConnection()->select(\Hacklar\Sql::raw('select 1'));

        self::assertFalse(\HH\Lib\C\contains($this->queries, 'select 2'));
        self::assertSame('select 1', \HH\Lib\C\last($this->queries));
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_lazily_refresh_database_without_migration_events_test(
): Awaitable<void> {
    await (new LazilyRefreshDatabaseWithoutMigrationEventsTest())->run();
}
