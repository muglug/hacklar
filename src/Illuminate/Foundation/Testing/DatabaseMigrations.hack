namespace Illuminate\Foundation\Testing;

/**
 * Laravel's DatabaseMigrations: run migrate:fresh before each test and
 * migrate:rollback after it, through the application's console kernel,
 * which must register the migrate commands.
 */
trait DatabaseMigrations
    implements \HackCompat\Testing\RunsDatabaseMigrations {
    require extends TestCase;
    use Traits\CanConfigureMigrationCommands;

    // Define hooks to migrate the database before and after each test.
    public async function runDatabaseMigrations(): Awaitable<void> {
        $this->beforeRefreshingDatabase();
        await $this->refreshTestDatabase();
        $this->afterRefreshingDatabase();
        $this->beforeApplicationDestroyed(async () ==> {
            await $this->artisan('migrate:rollback')->run();
            RefreshDatabaseState::$migrated = false;
        });
    }

    // Refresh a conventional test database.
    protected async function refreshTestDatabase(): Awaitable<void> {
        await $this->artisan('migrate:fresh', $this->migrateFreshUsing())
            ->assertSuccessful()
            ->run();
    }

    // Perform any work that should take place before the database has
    // started refreshing.
    protected function beforeRefreshingDatabase(): void {}

    // Perform any work that should take place once the database has
    // finished refreshing.
    protected function afterRefreshingDatabase(): void {}
}
