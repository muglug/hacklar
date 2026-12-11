namespace Hacklar\Test\Laravel\Database;

use namespace HH\Lib\IO;
use type Hacklar\Dialect;
use type Illuminate\Database\Schema\Blueprint;
use type Illuminate\Database\Schema\Grammars\Grammar;

/**
 * Manifest versions of laravel/framework's migration fixtures
 * (tests/Database/Fixtures/migrations and
 * tests/Integration/Database/Fixtures), each with up and down statements
 * built by a Blueprint, as the migration stubs build them.
 */
function fixture_create(
    string $table,
    (function(Blueprint): void) $columns,
    Dialect $dialect = Dialect::SQLITE,
    string $prefix = '',
): vec<\Hacklar\Sql> {
    $blueprint = new Blueprint(
        Grammar::for($dialect, shape('prefix' => $prefix)),
        $table,
        $columns,
    );
    $blueprint->create();
    return $blueprint->toSql();
}

function fixture_drop(
    string $table,
    Dialect $dialect = Dialect::SQLITE,
    string $prefix = '',
): vec<\Hacklar\Sql> {
    $blueprint = new Blueprint(
        Grammar::for($dialect, shape('prefix' => $prefix)),
        $table,
    );
    $blueprint->dropIfExists();
    return $blueprint->toSql();
}

// Fixtures/migrations/one: users and password_resets.
function migrations_one(
    Dialect $dialect = Dialect::SQLITE,
    string $prefix = '',
): vec<\HackCompat\Migration> {
    return vec[
        shape(
            'id' => '2016_01_01_000000_create_users_table',
            'statements' => fixture_create(
                'users',
                $table ==> {
                    $table->increments('id');
                    $table->string('name');
                    $table->string('email')->unique();
                    $table->string('password');
                    $table->rememberToken();
                    $table->timestamps();
                },
                $dialect,
                $prefix,
            ),
            'down' => fixture_drop('users', $dialect, $prefix),
        ),
        shape(
            'id' => '2016_01_01_100000_create_password_resets_table',
            'statements' => fixture_create(
                'password_resets',
                $table ==> {
                    $table->string('email')->index();
                    $table->string('token')->index();
                    $table->timestamp('created_at');
                },
                $dialect,
                $prefix,
            ),
            'down' => fixture_drop('password_resets', $dialect, $prefix),
        ),
    ];
}

// Fixtures/migrations/two: flights.
function migrations_two(
    Dialect $dialect = Dialect::SQLITE,
    string $prefix = '',
): vec<\HackCompat\Migration> {
    return vec[shape(
        'id' => '2016_01_01_200000_create_flights_table',
        'statements' => fixture_create(
            'flights',
            $table ==> {
                $table->increments('id');
                $table->string('name');
            },
            $dialect,
            $prefix,
        ),
        'down' => fixture_drop('flights', $dialect, $prefix),
    )];
}

// Integration/Database/Fixtures: members and a migration whose shouldRun()
// declines it.
function members_migrations(): vec<\HackCompat\Migration> {
    return vec[
        shape(
            'id' => '2014_10_12_000000_create_members_table',
            'statements' => fixture_create('members', $table ==> {
                $table->increments('id');
                $table->string('name');
                $table->string('email')->unique();
                $table->string('password');
                $table->rememberToken();
                $table->timestamps();
            }),
            'down' => fixture_drop('members'),
        ),
        shape(
            'id' => '2014_10_13_000000_skipped_migration',
            'statements' => fixture_create('skipped', $table ==> {
                $table->increments('id');
            }),
            'down' => fixture_drop('skipped'),
            'should_run' => () ==> false,
        ),
    ];
}

// A scripted console output and the handle its output is written to.
function scripted_output(): (\Illuminate\Console\OutputStyle, IO\MemoryHandle) {
    $output = new IO\MemoryHandle();
    return tuple(
        \Illuminate\Console\OutputStyle::scripted(
            new IO\MemoryHandle(),
            $output,
            new IO\MemoryHandle(),
            false,
        ),
        $output,
    );
}

// Runs a console command and returns its exit code and its output
// followed by its errors.
async function run_artisan(
    \Illuminate\Console\Application $artisan,
    vec<string> $arguments,
): Awaitable<(int, string)> {
    $output = new IO\MemoryHandle();
    $errors = new IO\MemoryHandle();
    $code = await $artisan->run(
        $arguments,
        \Illuminate\Console\OutputStyle::scripted(
            new IO\MemoryHandle(),
            $output,
            $errors,
            false,
        ),
    );
    return tuple($code, $output->getBuffer().$errors->getBuffer());
}

// The application a console command reads its environment from, as
// upstream's tests pass one to setLaravel(): a Foundation application in
// the testing environment, as phpunit.xml sets APP_ENV, so the production
// confirmation (ConfirmableTrait) does not ask. Building it leaves the
// global container as it was.
function testing_laravel(): \Illuminate\Foundation\Application {
    $container = \Illuminate\Container\Container::getInstance();
    $app = new \Illuminate\Foundation\Application((string)\sys_get_temp_dir());
    \Illuminate\Container\Container::setInstance($container);
    $app->detectEnvironment(() ==> 'testing');
    return $app;
}

// The command, given the testing application.
function with_testing_laravel<T as \Illuminate\Console\Command>(T $command): T {
    $command->setLaravel(testing_laravel());
    return $command;
}

// A console with the migration commands over $migrations on $db, sharing
// one migrator and ledger.
function migration_artisan(
    \Illuminate\Database\Connection $db,
    vec<\HackCompat\Migration> $migrations,
    ?string $schemaPath = null,
): \Illuminate\Console\Application {
    $repository =
        new \Illuminate\Database\Migrations\DatabaseMigrationRepository($db);
    $migrator = new \Illuminate\Database\Migrations\Migrator($repository, $db);
    $artisan = new \Illuminate\Console\Application();
    (new \Illuminate\Database\Console\Migrations\InstallCommand($repository))
        ->register($artisan);
    with_testing_laravel(
        new \Illuminate\Database\Console\Migrations\MigrateCommand(
            $migrator,
            $migrations,
            null,
            $schemaPath,
        ),
    )->register($artisan);
    with_testing_laravel(
        new \Illuminate\Database\Console\Migrations\RollbackCommand(
            $migrator,
            $migrations,
        ),
    )->register($artisan);
    with_testing_laravel(
        new \Illuminate\Database\Console\Migrations\ResetCommand(
            $migrator,
            $migrations,
        ),
    )->register($artisan);
    (
        new \Illuminate\Database\Console\Migrations\StatusCommand(
            $migrator,
            $migrations,
        )
    )->register($artisan);
    with_testing_laravel(
        new \Illuminate\Database\Console\Migrations\RefreshCommand(),
    )->register($artisan);
    return $artisan;
}
