namespace Hacklar\Test\Laravel\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Container\Container;
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Database\Console\Seeds\SeedCommand;
use type Illuminate\Database\Seeder;

final class DatabaseSeederTestSeeder extends Seeder {
    public vec<\Hacklar\Transaction> $runs = vec[];

    <<__Override>>
    public async function run(\Hacklar\Transaction $tx): Awaitable<void> {
        $this->runs[] = $tx;
    }
}

final class DatabaseSeederTestParentSeeder extends Seeder {
    public function __construct(private Seeder $child) {}

    <<__Override>>
    public async function run(\Hacklar\Transaction $_tx): Awaitable<void> {
        await $this->call($this->child);
    }
}

final class DatabaseSeederTestOnceSeeder extends Seeder {
    public function __construct(private Seeder $child) {}

    <<__Override>>
    public async function run(\Hacklar\Transaction $_tx): Awaitable<void> {
        await $this->callOnce($this->child);
        await $this->callOnce($this->child);
    }
}

/**
 * Port of laravel/framework tests/Database/DatabaseSeederTest.php.
 *
 * call() takes seeder instances, which Laravel resolves from class names
 * through the container, and run() receives the seeding transaction
 * rather than injected dependencies.
 *
 * Left out:
 * - testInjectDependenciesOnRunMethod and testSendParamsOnCallMethodWithDeps:
 *   run() is typed and takes the transaction; there is no container call.
 */
final class DatabaseSeederTest extends TestCase {
    public async function testCallResolveTheClassAndCallsRun(
    ): Awaitable<void> {
        $db = await SQLiteConnector::connect(':memory:');
        $container = new Container();
        $command = new SeedCommand(dict[], $db);
        list($style, $output) = scripted_output();
        $command->setOutput($style);
        $child = new DatabaseSeederTestSeeder();
        $seeder = new DatabaseSeederTestParentSeeder($child);
        $seeder->setContainer($container);
        $seeder->setCommand($command);

        await $db->transaction(async $tx ==> {
            await $seeder->invoke($tx);
            self::assertSame(vec[$tx], $child->runs);
        });

        self::assertStringContainsString(
            nameof DatabaseSeederTestSeeder,
            $output->getBuffer(),
        );
        self::assertStringContainsString('RUNNING', $output->getBuffer());
        self::assertStringContainsString('DONE', $output->getBuffer());
        self::assertContains(DatabaseSeederTestSeeder::class, Seeder::called());
    }

    public function testSetContainer(): void {
        $seeder = new DatabaseSeederTestSeeder();
        $container = new Container();
        self::assertSame($seeder, $seeder->setContainer($container));
    }

    public async function testSetCommand(): Awaitable<void> {
        $seeder = new DatabaseSeederTestSeeder();
        $command =
            new SeedCommand(dict[], await SQLiteConnector::connect(':memory:'));
        self::assertSame($seeder, $seeder->setCommand($command));
    }

    // Added: callOnce() skips seeders whose class has run.
    public async function testCallOnceSkipsCalledSeeders(): Awaitable<void> {
        Seeder::flushCalled();
        $db = await SQLiteConnector::connect(':memory:');
        $child = new DatabaseSeederTestSeeder();
        await $db->transaction(
            $tx ==> (new DatabaseSeederTestOnceSeeder($child))->invoke($tx),
        );
        self::assertCount(1, $child->runs);
    }
}

<<__EntryPoint>>
async function database_seeder_test(): Awaitable<void> {
    await (new DatabaseSeederTest())->run();
}
