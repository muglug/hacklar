namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Contracts\Database\Events\MigrationEvent;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Console\Migrations\{
    MigrateCommand,
    RollbackCommand,
};
use type Illuminate\Database\Events\{
    MigrationEnded,
    MigrationFailed,
    MigrationSkipped,
    MigrationStarted,
    MigrationsEnded,
    MigrationsStarted,
    NoPendingMigrations,
};
use type Illuminate\Database\Migrations\{DatabaseMigrationRepository, Migrator};
use type Illuminate\Support\Testing\Fakes\EventFake;
use function Hacklar\Test\Laravel\Database\{
    members_migrations,
    run_artisan,
    with_testing_laravel,
};

/**
 * Port of laravel/framework tests/Integration/Database/MigratorEventsTest.php.
 *
 * Event::fake() is an EventFake handed to the migrator, and --path is the
 * manifest the commands are built with (see
 * tests/laravel/Database/MigrationFixtures.hack): the members migration and
 * one whose should_run declines it. A migration is a manifest record, so
 * "instanceof Migration" checks the record's id. Options hold only the
 * keys the command passes, so pretend is always there, as in Laravel.
 * The failing migration runs invalid SQL, so the rethrown exception is the
 * driver's rather than "Jack ruined this migration".
 */
final class MigratorEventsTest extends TestCase {
    private static async function artisan(
        vec<\HackCompat\Migration> $migrations,
    ): Awaitable<(Artisan, EventFake<MigrationEvent>)> {
        $db = await SQLiteConnector::open(':memory:');
        $events = new EventFake<MigrationEvent>();
        $migrator =
            new Migrator(new DatabaseMigrationRepository($db), $db, $events);
        $artisan = new Artisan();
        with_testing_laravel(new MigrateCommand($migrator, $migrations))
            ->register($artisan);
        with_testing_laravel(new RollbackCommand($migrator, $migrations))
            ->register($artisan);
        return tuple($artisan, $events);
    }

    private static function pretend(
        MigrationsStarted $event,
        string $method,
        bool $pretend,
    ): bool {
        return $event->method === $method &&
            ($event->options['pretend'] ?? null) === $pretend;
    }

    private static function pretendEnded(
        MigrationsEnded $event,
        string $method,
        bool $pretend,
    ): bool {
        return $event->method === $method &&
            ($event->options['pretend'] ?? null) === $pretend;
    }

    public async function testMigrationEventsAreFired(): Awaitable<void> {
        list($artisan, $events) = await self::artisan(members_migrations());

        await run_artisan($artisan, vec['migrate']);
        await run_artisan($artisan, vec['migrate:rollback']);

        $events->assertDispatchedTimes<MigrationsStarted>(2);
        $events->assertDispatchedTimes<MigrationsEnded>(2);
        $events->assertDispatchedTimes<MigrationStarted>(2);
        $events->assertDispatchedTimes<MigrationEnded>(2);
        $events->assertDispatchedTimes<MigrationSkipped>(1);
    }

    public async function testMigrationEventsContainTheOptionsAndPretendFalse(
    ): Awaitable<void> {
        list($artisan, $events) = await self::artisan(members_migrations());

        await run_artisan($artisan, vec['migrate']);
        await run_artisan($artisan, vec['migrate:rollback']);

        $events->assertDispatched<MigrationsStarted>(
            $event ==> self::pretend($event, 'up', false),
        );
        $events->assertDispatched<MigrationsStarted>(
            $event ==> self::pretend($event, 'down', false),
        );
        $events->assertDispatched<MigrationsEnded>(
            $event ==> self::pretendEnded($event, 'up', false),
        );
        $events->assertDispatched<MigrationsEnded>(
            $event ==> self::pretendEnded($event, 'down', false),
        );
    }

    public async function testMigrationEventsContainTheOptionsAndPretendTrue(
    ): Awaitable<void> {
        list($artisan, $events) = await self::artisan(members_migrations());

        await run_artisan($artisan, vec['migrate', '--pretend']);
        await run_artisan($artisan, vec['migrate:rollback']);

        $events->assertDispatched<MigrationsStarted>(
            $event ==> self::pretend($event, 'up', true),
        );
        $events->assertDispatched<MigrationsEnded>(
            $event ==> self::pretendEnded($event, 'up', true),
        );
    }

    public async function testMigrationEventsContainTheMigrationAndMethod(
    ): Awaitable<void> {
        list($artisan, $events) = await self::artisan(members_migrations());

        await run_artisan($artisan, vec['migrate']);
        await run_artisan($artisan, vec['migrate:rollback']);

        $events->assertDispatched<MigrationsStarted>(
            $event ==> $event->method === 'up',
        );
        $events->assertDispatched<MigrationsStarted>(
            $event ==> $event->method === 'down',
        );
        $events->assertDispatched<MigrationsEnded>(
            $event ==> $event->method === 'up',
        );
        $events->assertDispatched<MigrationsEnded>(
            $event ==> $event->method === 'down',
        );

        $members = '2014_10_12_000000_create_members_table';
        foreach (vec['up', 'down'] as $method) {
            $events->assertDispatched<MigrationStarted>(
                $event ==> $event->method === $method &&
                    $event->migration['id'] === $members &&
                    $event->name === $members,
            );
            $events->assertDispatched<MigrationEnded>(
                $event ==> $event->method === $method &&
                    $event->migration['id'] === $members &&
                    $event->name === $members,
            );
        }
    }

    public async function testMigrationEndedEventContainsTheDuration(
    ): Awaitable<void> {
        list($artisan, $events) = await self::artisan(members_migrations());

        await run_artisan($artisan, vec['migrate']);
        await run_artisan($artisan, vec['migrate:rollback']);

        foreach (vec['up', 'down'] as $method) {
            $events->assertDispatched<MigrationEnded>(
                $event ==> $event->method === $method &&
                    $event->duration is float &&
                    $event->duration >= 0.0,
            );
        }
    }

    public async function testTheNoMigrationEventIsFiredWhenNothingToMigrate(
    ): Awaitable<void> {
        list($artisan, $events) = await self::artisan(vec[]);

        await run_artisan($artisan, vec['migrate']);
        await run_artisan($artisan, vec['migrate:rollback']);

        $events->assertDispatched<NoPendingMigrations>(
            $event ==> $event->method === 'up',
        );
        $events->assertDispatched<NoPendingMigrations>(
            $event ==> $event->method === 'down',
        );
    }

    public async function testMigrationSkippedEventIsFired(): Awaitable<void> {
        list($artisan, $events) =
            await self::artisan(vec[members_migrations()[1]]);

        await run_artisan($artisan, vec['migrate']);

        $events->assertDispatched<MigrationSkipped>(
            $event ==>
                $event->migrationName === '2014_10_13_000000_skipped_migration',
        );
    }

    public async function testMigrationFailedEventIsFired(): Awaitable<void> {
        $failing = shape(
            'id' => '2014_10_14_000000_failing_migration',
            'statements' => vec[\Hacklar\Sql::raw('CREATE TABLE')],
        );
        list($artisan, $events) = await self::artisan(vec[$failing]);

        $exception = null;
        try {
            await run_artisan($artisan, vec['migrate']);
        } catch (\Throwable $e) {
            $exception = $e;
        }
        // The migration exception was rethrown.
        self::assertNotNull($exception);

        $events->assertDispatchedTimes<MigrationStarted>(1);
        $events->assertNotDispatched<MigrationEnded>();
        $events->assertNotDispatched<MigrationsEnded>();

        $events->assertDispatched<MigrationFailed>(
            $event ==> $event->method === 'up' &&
                $event->migration['id'] ===
                    '2014_10_14_000000_failing_migration' &&
                $event->name === '2014_10_14_000000_failing_migration' &&
                $event->exception === $exception,
        );
    }
}

<<__EntryPoint>>
async function migrator_events_test(): Awaitable<void> {
    await (new MigratorEventsTest())->run();
}
