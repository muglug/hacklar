namespace Hacklar\Test\Laravel\Integration\Database\Sqlite\Console;

use namespace Hacklar\Test\Laravel\Database as Fixtures;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{DatabaseManager, SQLiteConnection};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Console\WipeCommand;
use type Illuminate\Database\Console\Migrations\FreshCommand;
use type Illuminate\Database\Migrations\{DatabaseMigrationRepository, Migrator};

/**
 * Port of laravel/framework
 * tests/Integration/Database/Sqlite/Console/MigrateFreshCommandWithJournalModeWalTest.php.
 *
 * Laravel copies a fixture database already in WAL mode; here the
 * database is a temp file opened with journal_mode wal and migrated
 * first. Migrations are a registered manifest, so --path and --realpath
 * are not offered. testProhibitedDestructiveCommandsDoNotRun is a Hack
 * addition for DB::prohibitDestructiveCommands().
 */
final class MigrateFreshCommandWithJournalModeWalTest extends TestCase {
    public async function testRunningMigrateFreshCommandWithWalJournalMode(
    ): Awaitable<void> {
        $path = \sys_get_temp_dir().'/hacklar-wal-'.\getmypid().'.sqlite';
        \file_put_contents($path, '');
        try {
            $config = dict[
                'driver' => 'sqlite',
                'database' => $path,
                'journal_mode' => 'wal',
            ];
            $db = new SQLiteConnection(
                await (new SQLiteConnector())->connect($config),
                $path,
                '',
                $config,
            );
            $manager = new DatabaseManager();
            $manager->add('default', $db, null);
            $artisan =
                Fixtures\migration_artisan($db, Fixtures\migrations_one());
            Fixtures\with_testing_laravel(
                new FreshCommand(
                    new Migrator(new DatabaseMigrationRepository($db), $db),
                ),
            )->register($artisan);
            Fixtures\with_testing_laravel(new WipeCommand($manager))
                ->register($artisan);

            await Fixtures\run_artisan($artisan, vec['migrate']);
            self::assertSame(
                'wal',
                await (
                    $db->getSchemaBuilder()
                        as \Illuminate\Database\Schema\SQLiteBuilder
                )
                    ->pragma('journal_mode'),
            );
            list($code, $_) =
                await Fixtures\run_artisan($artisan, vec['migrate:fresh']);

            self::assertSame(0, $code);
            self::assertTrue(await $db->getSchemaBuilder()->hasTable('users'));
        } finally {
            foreach (vec['', '-wal', '-shm'] as $suffix) {
                if (\file_exists($path.$suffix)) \unlink($path.$suffix);
            }
        }
    }

    public async function testProhibitedDestructiveCommandsDoNotRun(
    ): Awaitable<void> {
        $path = \sys_get_temp_dir().'/hacklar-prohibit-'.\getmypid().'.sqlite';
        \file_put_contents($path, '');
        \Illuminate\Support\Facades\DB::prohibitDestructiveCommands();
        try {
            $config = dict['driver' => 'sqlite', 'database' => $path];
            $db = new SQLiteConnection(
                await (new SQLiteConnector())->connect($config),
                $path,
                '',
                $config,
            );
            $manager = new DatabaseManager();
            $manager->add('default', $db, null);
            $artisan =
                Fixtures\migration_artisan($db, Fixtures\migrations_one());
            Fixtures\with_testing_laravel(
                new FreshCommand(
                    new Migrator(new DatabaseMigrationRepository($db), $db),
                ),
            )->register($artisan);
            Fixtures\with_testing_laravel(new WipeCommand($manager))
                ->register($artisan);
            await Fixtures\run_artisan($artisan, vec['migrate']);

            foreach (vec['migrate:fresh', 'db:wipe'] as $command) {
                list($code, $output) = await Fixtures\run_artisan(
                    $artisan,
                    vec[$command, '--force'],
                );
                self::assertSame(1, $code);
                self::assertStringContainsString('prohibited', $output);
            }
            self::assertTrue(await $db->getSchemaBuilder()->hasTable('users'));

            \Illuminate\Support\Facades\DB::prohibitDestructiveCommands(false);
            list($code, $_) =
                await Fixtures\run_artisan($artisan, vec['db:wipe', '--force']);
            self::assertSame(0, $code);
            self::assertFalse(await $db->getSchemaBuilder()->hasTable('users'));
        } finally {
            \Illuminate\Support\Facades\DB::prohibitDestructiveCommands(false);
            if (\file_exists($path)) \unlink($path);
        }
    }
}

<<__EntryPoint>>
async function laravel_integration_database_sqlite_console_migrate_fresh_wal_test(
): Awaitable<void> {
    await (new MigrateFreshCommandWithJournalModeWalTest())->run();
}
