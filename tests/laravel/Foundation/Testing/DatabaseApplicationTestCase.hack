namespace Hacklar\Test\Laravel\Foundation\Testing;

use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\{
    DatabaseMigrationRepository,
    Migrator,
};
use type Illuminate\Database\Console\Migrations\{
    FreshCommand,
    InstallCommand,
    MigrateCommand,
    RollbackCommand,
};
use type Illuminate\Foundation\Application;

/**
 * The application the database testing ports run against: an in-memory
 * SQLite connection as the default connection, and the migrate commands
 * over a small manifest with a users table, registered on the
 * application's console as an application registers its own.
 */
abstract class DatabaseApplicationTestCase extends ApplicationTestCase {
    // Seeders run by db:seed and migrate:fresh --seed.
    protected dict<string, (function(\Hacklar\Transaction): Awaitable<void>)>
        $seeders = dict[];

    protected function migrations(): vec<\HackCompat\Migration> {
        return vec[shape(
            'id' => '2024_01_01_000000_create_users_table',
            'statements' => vec[\Hacklar\Sql::raw(
                'CREATE TABLE users (id INTEGER PRIMARY KEY, name VARCHAR(100) NOT NULL, deleted_at VARCHAR(30) NULL)',
            )],
            'down' => vec[\Hacklar\Sql::raw('DROP TABLE users')],
        )];
    }

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = await parent::createApplication();
        $db = await SQLiteConnector::connect(':memory:');
        $manager = new DatabaseManager();
        $manager->add('default', $db, null);
        $app->instance<DatabaseManager>($manager);
        $app->instance<Connection>($db);
        $migrations = $this->migrations();
        $seeders = dict[];
        foreach ($this->seeders as $name => $seed)
            $seeders[$name] =
                () ==> new \HackCompat\Database\CallbackSeeder($seed);
        $app->container()->extend<Artisan>(($console, $_) ==> {
            $repository = new DatabaseMigrationRepository($db);
            $migrator = new Migrator($repository, $db);
            (new InstallCommand($repository))->register($console);
            (new MigrateCommand($migrator, $migrations))->register($console);
            (new RollbackCommand($migrator, $migrations))->register($console);
            (new FreshCommand($migrator))->register($console);
            (new \Illuminate\Database\Console\WipeCommand($manager))
                ->register($console);
            (new \Illuminate\Database\Console\Seeds\SeedCommand($seeders, $db))
                ->register($console);
            return $console;
        });
        return $app;
    }
}
