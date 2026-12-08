namespace Hacklar\Test\Laravel\Integration\Database;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connectors\SQLiteConnector;

/**
 * Port of laravel/framework
 * tests/Integration/Database/ConnectionThreadsCountTest.php. It runs on
 * SQLite in make test-sqlite and, with DB_CONNECTION=mysql, on the MySQL
 * test database in make test-mysql.
 */
final class ConnectionThreadsCountTest extends TestCase {
    public async function testGetThreadsCount(): Awaitable<void> {
        if (\App\setting('DB_CONNECTION', 'sqlite') === 'mysql') {
            $count = await (await \App\connect())->threadCount();
            self::assertGreaterThan(0, $count as nonnull);
            return;
        }
        $count = await (await SQLiteConnector::connect(':memory:'))
            ->threadCount();
        // SQLite does not support connection count.
        self::assertNull($count);
    }
}

<<__EntryPoint>>
async function connection_threads_count_test(): Awaitable<void> {
    await (new ConnectionThreadsCountTest())->run();
}
