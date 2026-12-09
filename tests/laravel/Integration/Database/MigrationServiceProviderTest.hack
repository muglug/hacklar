namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{DatabaseManager, MigrationServiceProvider};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\{
    MigrationRepositoryInterface,
    Migrator,
};
use type Illuminate\Foundation\Application;

/**
 * Port of laravel/framework tests/Integration/Database/MigrationServiceProviderTest.php.
 *
 * Laravel's 'migrator' container key is the Migrator class here, so the
 * case resolves the migrator twice and checks it is the one singleton,
 * built on the repository the provider registers. The application gets a
 * DatabaseManager with an in-memory SQLite connection.
 */
final class MigrationServiceProviderTest extends TestCase {
    public async function testContainerCanBuildMigrator(): Awaitable<void> {
        $app = new Application(__DIR__);
        $manager = new DatabaseManager($app);
        $manager->add('sqlite', await SQLiteConnector::open(':memory:'), null);
        $app->instance<DatabaseManager>($manager);
        $app->register(new MigrationServiceProvider($app));

        $fromString = $app->make<Migrator>();
        $fromClass = $app->make<Migrator>();

        self::assertSame($fromString, $fromClass);
        self::assertSame(
            $app->make<MigrationRepositoryInterface>(),
            $fromClass->getRepository(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_database_migration_service_provider_test(
): Awaitable<void> {
    await (new MigrationServiceProviderTest())->run();
}
