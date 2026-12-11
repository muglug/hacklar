namespace Hacklar\Test\Laravel\Integration\Migration;

use type HH\Lib\Ref;
use type Hacklar\Sql;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Migrations\{DatabaseMigrationRepository, Migrator};
use function Hacklar\Test\Laravel\Database\{migration_artisan, run_artisan};

/**
 * Port of laravel/framework tests/Integration/Migration/StatusCommandTest.php.
 *
 * The fixtures are manifest migrations over an in-memory SQLite database;
 * Laravel's shouldRun() is the 'should_run' check. A check is synchronous
 * here, so the add_name_to_flights_table migration's check (Laravel's
 * Schema::hasTable('flights')) records that it ran and returns true, and
 * the third case asserts migrate:status did not evaluate it before the
 * pending migration it depends on. migrate:status --pending is a flag:
 * Laravel's optional value, returned as the exit code (100) when
 * migrations are pending, is not offered, so that assertion is left out.
 */
final class StatusCommandTest extends \Hacklar\Test\Laravel\TestCase {
    private static async function database(): Awaitable<Connection> {
        $db = await SQLiteConnector::open(':memory:');
        await (new DatabaseMigrationRepository($db))->createRepository();
        return $db;
    }

    private static function fixtures(): vec<\HackCompat\Migration> {
        return vec[
            shape(
                'id' => '2014_10_12_000000_create_people_table',
                'statements' => vec[Sql::raw(
                    'CREATE TABLE people (id INTEGER PRIMARY KEY, first_name VARCHAR(255), last_name VARCHAR(255))',
                )],
                'down' => vec[Sql::raw('DROP TABLE people')],
            ),
            shape(
                'id' => '2017_10_04_000000_add_age_to_people',
                'statements' => vec[
                    Sql::raw('ALTER TABLE people ADD COLUMN age INTEGER NULL'),
                ],
                'should_run' => () ==> false,
            ),
        ];
    }

    private static function statusFixtures(
        Ref<bool> $checked,
    ): vec<\HackCompat\Migration> {
        return vec[
            shape(
                'id' => '2024_01_01_000000_create_airlines_table',
                'statements' => vec[
                    Sql::raw('CREATE TABLE airlines (id INTEGER PRIMARY KEY)'),
                ],
                'should_run' => () ==> false,
            ),
            shape(
                'id' => '2024_01_02_000000_create_flights_table',
                'statements' => vec[
                    Sql::raw('CREATE TABLE flights (id INTEGER PRIMARY KEY)'),
                ],
            ),
            shape(
                'id' => '2024_01_03_000000_add_name_to_flights_table',
                'statements' => vec[Sql::raw(
                    'ALTER TABLE flights ADD COLUMN name VARCHAR(255) NULL',
                )],
                'should_run' => () ==> {
                    $checked->value = true;
                    return true;
                },
            ),
        ];
    }

    private static function migrator(Connection $db): Migrator {
        return new Migrator(new DatabaseMigrationRepository($db), $db);
    }

    public async function testMigrationsThatShouldNotRunAreReportedAsSkipped(
    ): Awaitable<void> {
        $db = await self::database();
        await self::migrator($db)->runPending(self::fixtures());

        list($code, $output) = await run_artisan(
            migration_artisan($db, self::fixtures()),
            vec['migrate:status'],
        );

        self::assertSame(0, $code);
        self::assertStringContainsString('Skipped', $output);
        self::assertStringNotContainsString('Pending', $output);
    }

    public async function testSkippedMigrationsAreNotConsideredPending(
    ): Awaitable<void> {
        $db = await self::database();
        await self::migrator($db)->runPending(self::fixtures());

        list($code, $output) = await run_artisan(
            migration_artisan($db, self::fixtures()),
            vec['migrate:status', '--pending'],
        );

        self::assertSame(0, $code);
        self::assertStringContainsString('No pending migrations', $output);
    }

    public async function testShouldRunIsNotEvaluatedAfterThePendingMigrationsItMayDependOn(
    ): Awaitable<void> {
        $db = await self::database();
        $checked = new Ref(false);
        $fixtures = self::statusFixtures($checked);

        list(, $output) = await run_artisan(
            migration_artisan($db, $fixtures),
            vec['migrate:status', '--pending'],
        );

        self::assertStringNotContainsString(
            '2024_01_01_000000_create_airlines_table',
            $output,
        );
        self::assertStringContainsString(
            '2024_01_02_000000_create_flights_table',
            $output,
        );
        self::assertStringContainsString(
            '2024_01_03_000000_add_name_to_flights_table',
            $output,
        );
        self::assertFalse($checked->value);

        await self::migrator($db)->runPending($fixtures);

        $schema = $db->getSchemaBuilder();
        self::assertFalse(await $schema->hasTable('airlines'));
        self::assertTrue(await $schema->hasColumn('flights', 'name'));
    }
}

<<__EntryPoint>>
async function laravel_integration_migration_status_command_test(
): Awaitable<void> {
    await (new StatusCommandTest())->run();
}
