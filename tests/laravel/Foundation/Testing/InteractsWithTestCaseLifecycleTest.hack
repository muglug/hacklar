namespace Hacklar\Test\Laravel\Foundation\Testing;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\{Connection, DatabaseManager};
use type Illuminate\Database\Connectors\SQLiteConnector;
use type Illuminate\Foundation\Application;

/**
 * Port of laravel/framework
 * tests/Foundation/Testing/InteractsWithTestCaseLifecycleTest.php.
 *
 * The connection is opened by the test and the manager closes it; a
 * closed connection here rejects queries rather than dropping its PDO.
 *
 * Left out:
 * - testTearDownWithoutDatabaseManager, testTearDownWithMockedDatabaseManager:
 *   the container takes typed keys, so 'db' cannot hold another object,
 *   and there is no Mockery.
 */
final class InteractsWithTestCaseLifecycleTest extends TestCase {
    public async function testDatabaseConnectionsAreDisconnectedWhenTheTestEnvironmentIsTornDown(
    ): Awaitable<void> {
        $connection = await SQLiteConnector::connect(':memory:');
        await $connection->select(\Hacklar\Sql::raw('SELECT 1'));
        $testCase = new LifecycleTestCase($connection);
        await $testCase->setUpEnvironment();
        await $testCase->tearDownEnvironment();
        await self::assertThrowsAsync(
            \Throwable::class,
            () ==> $connection->select(\Hacklar\Sql::raw('SELECT 1')),
        );
    }

    public async function testCallbacksRunAroundTheApplication(
    ): Awaitable<void> {
        $connection = await SQLiteConnector::connect(':memory:');
        $testCase = new LifecycleTestCase($connection);
        $created = new \HH\Lib\Ref(0);
        $testCase->afterApplicationCreated(() ==> {
            $created->value++;
        });
        await $testCase->setUpEnvironment();
        self::assertSame(1, $created->value);
        $testCase->afterApplicationCreated(() ==> {
            $created->value++;
        });
        self::assertSame(2, $created->value);
        await $testCase->tearDownEnvironment();
    }
}

final class LifecycleTestCase extends \Illuminate\Foundation\Testing\TestCase {
    public function __construct(private Connection $connection) {}

    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = new Application((string)\sys_get_temp_dir());
        $manager = new DatabaseManager();
        $manager->add('testing', $this->connection, null);
        $app->instance<DatabaseManager>($manager);
        return $app;
    }

    public function setUpEnvironment(): Awaitable<void> {
        return $this->setUpTheTestEnvironment();
    }

    public function tearDownEnvironment(): Awaitable<void> {
        return $this->tearDownTheTestEnvironment();
    }
}

<<__EntryPoint>>
async function laravel_foundation_testing_interacts_with_test_case_lifecycle_test(
): Awaitable<void> {
    await (new InteractsWithTestCaseLifecycleTest())->run();
}
