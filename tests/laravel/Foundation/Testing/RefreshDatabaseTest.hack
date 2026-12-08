namespace Hacklar\Test\Laravel\Foundation\Testing;

use type Hacklar\Test\Laravel\Foundation\Testing\Fixtures\ConsoleKernelSpy;
use type Illuminate\Contracts\Console\Kernel as ConsoleKernelContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Testing\{RefreshDatabase, RefreshDatabaseState};

/**
 * Port of laravel/framework tests/Foundation/Testing/RefreshDatabaseTest.php.
 *
 * The test case runs against an in-memory SQLite application whose
 * console kernel is a spy from the start, as the trait refreshes the
 * database before each test. Laravel's $dropViews and $dropTypes
 * properties are read through the shouldDropViews()/shouldDropTypes()
 * overrides (reset in setUp(), as one instance runs every test), and the migrate:fresh options are command-line tokens.
 * testTestTransactionIsRolledBackWhenTheTestLeavesATransactionOpen becomes
 * testTheTestRunsInsideATransaction: the test transaction here wraps the
 * test body and ends with it, so the test checks that it is open.
 * RefreshDatabaseMigratesTest adds a run against the real migrate
 * commands and migration manifest.
 */
final class RefreshDatabaseTest extends DatabaseApplicationTestCase {
    use RefreshDatabase;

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

    public async function testRefreshTestDatabaseDefault(): Awaitable<void> {
        $kernel = new ConsoleKernelSpy();
        $this->app->instance<ConsoleKernelContract>($kernel);
        await $this->refreshTestDatabase();
        self::assertSame(vec[tuple('migrate:fresh', vec[])], $kernel->calls);
    }

    public async function testRefreshTestDatabaseWithDropViewsOption(
    ): Awaitable<void> {
        $this->dropViews = true;
        $kernel = new ConsoleKernelSpy();
        $this->app->instance<ConsoleKernelContract>($kernel);
        await $this->refreshTestDatabase();
        self::assertSame(
            vec[tuple('migrate:fresh', vec['--drop-views'])],
            $kernel->calls,
        );
    }

    public async function testRefreshTestDatabaseWithDropTypesOption(
    ): Awaitable<void> {
        $this->dropTypes = true;
        $kernel = new ConsoleKernelSpy();
        $this->app->instance<ConsoleKernelContract>($kernel);
        await $this->refreshTestDatabase();
        self::assertSame(
            vec[tuple('migrate:fresh', vec['--drop-types'])],
            $kernel->calls,
        );
    }

    public async function testInMemoryDatabaseIsDetected(): Awaitable<void> {
        self::assertTrue(await $this->usingInMemoryDatabase());
        self::assertTrue(await $this->usingInMemoryDatabases());
    }

    public function testTheTestRunsInsideATransaction(): void {
        self::assertSame(1, $this->getConnection()->transactionLevel());
    }
}

// Runs RefreshDatabase against the application's migrate commands.
final class RefreshDatabaseMigratesTest extends DatabaseApplicationTestCase {
    use RefreshDatabase;

    public async function testTheManifestIsMigrated(): Awaitable<void> {
        await $this->assertDatabaseEmpty('users');
        await $this->getConnection()->statement(
            \Hacklar\Sql::raw(
                "INSERT INTO users (id, name) VALUES (1, 'Taylor')",
            ),
        );
        await $this->assertDatabaseHas('users', dict['name' => 'Taylor']);
        await $this->assertDatabaseCount('lara_migrations', 1);
    }

    public async function testEachTestStartsEmpty(): Awaitable<void> {
        await $this->assertDatabaseMissing('users', dict['name' => 'Taylor']);
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_refresh_database_test(
): Awaitable<void> {
    await (new RefreshDatabaseTest())->run();
    await (new RefreshDatabaseMigratesTest())->run();
}
