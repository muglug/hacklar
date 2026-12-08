namespace Illuminate\Foundation\Testing;

use namespace HH\Lib\C;

/**
 * Laravel's RefreshDatabase: migrate the database once with migrate:fresh,
 * through the application's console kernel, then run each test in a
 * transaction. Hack differences:
 * - The application must register the migrate commands (for example
 *   Illuminate\Database\Console\Migrations\FreshCommand with the app's
 *   migration manifest); the command must succeed.
 * - An in-memory SQLite database (detected with PRAGMA database_list) is
 *   migrated for every test, as its handle cannot outlive the
 *   application; Laravel keeps the PDO in RefreshDatabaseState.
 * - The transaction wraps setUp(), the test and tearDown(); see
 *   DatabaseTransactions for after-commit callbacks.
 * - Override connectionsToTransact() for Laravel's property.
 */
trait RefreshDatabase implements \HackCompat\Testing\RefreshesDatabase {
    require extends TestCase;
    use Traits\CanConfigureMigrationCommands;

    // Define hooks to migrate the database before and after each test.
    public async function refreshDatabase(): Awaitable<void> {
        $this->beforeRefreshingDatabase();
        await $this->refreshTestDatabase();
        $this->afterRefreshingDatabase();
    }

    // Determine if any of the connections transacting is using in-memory
    // databases.
    protected async function usingInMemoryDatabases(): Awaitable<bool> {
        foreach ($this->connectionsToTransact() as $name)
            if (await $this->usingInMemoryDatabase($name)) return true;
        return false;
    }

    // Determine if a given database connection is an in-memory database.
    protected async function usingInMemoryDatabase(
        ?string $name = null,
    ): Awaitable<bool> {
        $connection = $this->getConnection($name);
        if ($connection->dialect() !== \Hacklar\Dialect::SQLITE) return false;
        $rows = await $connection->select(\Hacklar\Sql::raw(
            "SELECT file FROM pragma_database_list WHERE name = 'main'",
        ));
        $file = C\first($rows)['file'] ?? null;
        return $file is null || $file === '';
    }

    // Refresh a conventional test database.
    protected async function refreshTestDatabase(): Awaitable<void> {
        $inMemory = await $this->usingInMemoryDatabases();
        if ($inMemory || !RefreshDatabaseState::$migrated) {
            if ($this->shouldDispatchMigrationEvents())
                await $this->migrateDatabases();
            else
                await $this->migrateDatabasesWithoutEvents();
            if (!$inMemory) RefreshDatabaseState::$migrated = true;
        }
        await $this->beginDatabaseTransaction();
    }

    // Migrate the database.
    protected async function migrateDatabases(): Awaitable<void> {
        await $this->artisan('migrate:fresh', $this->migrateFreshUsing())
            ->assertSuccessful()
            ->run();
    }

    // Migrate the database without dispatching connection events.
    protected async function migrateDatabasesWithoutEvents(): Awaitable<void> {
        $connections = vec[];
        foreach ($this->connectionsToTransact() as $name) {
            $connection = $this->getConnection($name);
            $connections[] =
                tuple($connection, $connection->getEventDispatcher());
            $connection->unsetEventDispatcher();
        }
        try {
            await $this->migrateDatabases();
        } finally {
            foreach ($connections as list($connection, $dispatcher))
                if ($dispatcher is nonnull)
                    $connection->setEventDispatcher($dispatcher);
        }
    }

    // Begin a database transaction on the testing database.
    public async function beginDatabaseTransaction(): Awaitable<void> {
        foreach ($this->connectionsToTransact() as $name)
            $this->wrapTestIn(
                \HackCompat\Testing\TestTransaction::scope(
                    $this->getConnection($name),
                ),
            );
    }

    // The database connections that should have transactions; null is
    // the default connection.
    protected function connectionsToTransact(): vec<?string> {
        return vec[null];
    }

    // Perform any work that should take place before the database has
    // started refreshing.
    protected function beforeRefreshingDatabase(): void {}

    // Perform any work that should take place once the database has
    // finished refreshing.
    protected function afterRefreshingDatabase(): void {}
}
