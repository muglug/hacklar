namespace Hacklar\Test\Laravel\Foundation\Testing;

use type Hacklar\Test\Laravel\Foundation\Testing\Fixtures\ConsoleKernelSpy;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernelContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Testing\{
    DatabaseMigrations,
    RefreshDatabaseState,
};

/**
 * Port of laravel/framework tests/Foundation/Testing/DatabaseMigrationsTest.php.
 *
 * The console kernel is a spy from the start, as the trait migrates
 * before each test; each test binds a fresh spy and runs the migrations
 * again, after dropping the rollback the automatic setup registered.
 * The rollback the trait registers is checked by a callback
 * registered after it, as the callbacks run in the order they were
 * registered. $dropViews and $dropTypes are read through the
 * shouldDropViews()/shouldDropTypes() overrides, and the options are
 * command-line tokens; setUp() resets them, as one test case instance
 * runs every test. DatabaseMigrationsRunTest adds a run against the
 * real migrate commands.
 */
final class DatabaseMigrationsTest extends DatabaseApplicationTestCase {
    use DatabaseMigrations;

    public bool $dropViews = false;
    public bool $dropTypes = false;

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $app->instance<ConsoleKernelContract>(new ConsoleKernelSpy());
        return $app;
    }

    <<__Override>>
    protected function setUp(): void {
        RefreshDatabaseState::$migrated = false;
        $this->dropViews = false;
        $this->dropTypes = false;
    }

    <<__Override>>
    protected function tearDown(): void {
        RefreshDatabaseState::$migrated = false;
    }

    <<__Override>>
    protected function shouldDropViews(): bool {
        return $this->dropViews;
    }

    <<__Override>>
    protected function shouldDropTypes(): bool {
        return $this->dropTypes;
    }

    private async function assertMigrations(
        vec<string> $options,
    ): Awaitable<void> {
        // Drop the rollback the automatic setup registered.
        $this->beforeApplicationDestroyedCallbacks = vec[];
        $kernel = new ConsoleKernelSpy();
        $this->app->instance<ConsoleKernelContract>($kernel);
        await $this->runDatabaseMigrations();
        $this->beforeApplicationDestroyed(async () ==> {
            self::assertSame(
                vec[
                    tuple('migrate:fresh', $options),
                    tuple('migrate:rollback', vec[]),
                ],
                $kernel->calls,
            );
        });
        self::assertSame(vec[tuple('migrate:fresh', $options)], $kernel->calls);
    }

    public function testRefreshTestDatabaseDefault(): Awaitable<void> {
        return $this->assertMigrations(vec[]);
    }

    public function testRefreshTestDatabaseWithDropViewsOption(
    ): Awaitable<void> {
        $this->dropViews = true;
        return $this->assertMigrations(vec['--drop-views']);
    }

    public function testRefreshTestDatabaseWithDropTypesOption(
    ): Awaitable<void> {
        $this->dropTypes = true;
        return $this->assertMigrations(vec['--drop-types']);
    }
}

// Runs DatabaseMigrations against the application's migrate commands.
final class DatabaseMigrationsRunTest extends DatabaseApplicationTestCase {
    use DatabaseMigrations;

    public async function testTheManifestIsMigrated(): Awaitable<void> {
        await $this->assertDatabaseEmpty('users');
        await $this->assertDatabaseCount('lara_migrations', 1);
        $this->beforeApplicationDestroyed(async () ==> {
            await $this->assertDatabaseCount('lara_migrations', 0);
        });
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_database_migrations_test(
): Awaitable<void> {
    await (new DatabaseMigrationsTest())->run();
    await (new DatabaseMigrationsRunTest())->run();
}
