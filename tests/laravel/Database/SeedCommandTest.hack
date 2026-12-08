namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Console\Application as Artisan;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Console\Seeds\SeedCommand;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Database\Seeder;

final class SeedCommandTestSeeder extends Seeder {
    public int $runs = 0;
    public bool $unguarded = false;
    public bool $quiet = false;

    <<__Override>>
    public async function run(\Hacklar\Transaction $_tx): Awaitable<void> {
        $this->runs++;
        $this->unguarded = Model::isUnguarded();
        $this->quiet = \Hacklar\ModelEventContext::isQuiet();
    }
}

final class SeedCommandTestFailingSeeder extends Seeder {
    <<__Override>>
    public async function run(\Hacklar\Transaction $tx): Awaitable<void> {
        await $tx->execute(
            \Hacklar\Sql::raw('INSERT INTO seeded (name) VALUES (\'a\')'),
        );
        throw new \RuntimeException('Seeding failed.');
    }
}

final class UserWithoutModelEventsSeeder extends Seeder {
    use \Illuminate\Database\Console\Seeds\WithoutModelEvents;

    public bool $quiet = false;

    <<__Override>>
    public async function run(\Hacklar\Transaction $_tx): Awaitable<void> {
        $this->quiet = \Hacklar\ModelEventContext::isQuiet();
    }
}

/**
 * Port of laravel/framework tests/Database/SeedCommandTest.php.
 *
 * Seeders are registered with the command by name, where Laravel resolves
 * classes through the container, and run in one transaction on the
 * command's connection, so there is no default connection to switch:
 * testFailedSeederRestoresPreviousDefaultConnection checks the failed
 * seeder's writes are rolled back instead. Muted model events are checked
 * through the model event context, as there is no NullDispatcher swap.
 *
 * Left out:
 * - testProhibitable: Laravel's Prohibitable trait is not ported.
 */
final class SeedCommandTest extends TestCase {
    private static function artisan(
        Connection $db,
        dict<string, (function(): Seeder)> $seeders,
    ): Artisan {
        $artisan = new Artisan();
        (new SeedCommand($seeders, $db))->register($artisan);
        return $artisan;
    }

    public async function testHandle(): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        $seeder = new SeedCommandTestSeeder();
        list($code, $output) = await run_artisan(
            self::artisan($db, dict['DatabaseSeeder' => () ==> $seeder]),
            vec['db:seed', '--force'],
        );
        self::assertSame(0, $code);
        self::assertSame(1, $seeder->runs);
        self::assertTrue($seeder->unguarded);
        self::assertFalse($seeder->quiet);
        self::assertFalse(Model::isUnguarded());
        self::assertStringContainsString('Seeding database.', $output);
    }

    public async function testFailedSeederRestoresPreviousDefaultConnection(
    ): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        await $db->statement(
            \Hacklar\Sql::raw('CREATE TABLE seeded (name VARCHAR(10))'),
        );
        await self::assertThrowsAsync(
            \RuntimeException::class,
            () ==> run_artisan(
                self::artisan(
                    $db,
                    dict[
                        'DatabaseSeeder' => () ==>
                            new SeedCommandTestFailingSeeder(),
                    ],
                ),
                vec['db:seed', '--force'],
            ),
            'Seeding failed.',
        );
        self::assertSame(
            0,
            \Hacklar\Value::integer(
                (
                    await $db->select(
                        \Hacklar\Sql::raw('SELECT COUNT(*) AS n FROM seeded'),
                    )
                )[0]['n'] ??
                    null,
            ),
        );
    }

    public async function testWithoutModelEvents(): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        $seeder = new UserWithoutModelEventsSeeder();
        list($code, $output) = await run_artisan(
            self::artisan(
                $db,
                dict['UserWithoutModelEventsSeeder' => () ==> $seeder],
            ),
            vec[
                'db:seed',
                '--force',
                '--class='.nameof UserWithoutModelEventsSeeder,
            ],
        );
        self::assertSame(0, $code);
        self::assertTrue($seeder->quiet);
        self::assertFalse(\Hacklar\ModelEventContext::isQuiet());
        self::assertStringContainsString('DONE', $output);
    }

    // Added: an unknown class fails as Laravel's container does.
    public async function testUnknownSeederClassFails(): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        await self::assertThrowsAsync(
            \InvalidArgumentException::class,
            () ==> run_artisan(self::artisan($db, dict[]), vec['db:seed']),
            'Target class [DatabaseSeeder] does not exist.',
        );
    }
}

<<__EntryPoint>>
async function seed_command_test(): Awaitable<void> {
    await (new SeedCommandTest())->run();
}
