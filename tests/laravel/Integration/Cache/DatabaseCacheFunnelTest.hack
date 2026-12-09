namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Sql;
use type Illuminate\Cache\{DatabaseStore, Repository};
use type Illuminate\Database\Connection;

/**
 * Port of laravel/framework tests/Integration/Cache/DatabaseCacheFunnelTest.php.
 *
 * Cache::store('database') is a Repository over a DatabaseStore on a fresh
 * in-memory SQLite database per test, with the cache and cache_locks tables
 * the cache migration creates.
 */
final class DatabaseCacheFunnelTest extends CacheFunnelTestCase {
    private ?Repository $repository = null;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        $db = await self::database();
        $this->repository = new Repository(new DatabaseStore($db, 'cache'));
        try {
            await parent::runTest($test);
        } finally {
            $this->repository = null;
            await $db->close();
        }
    }

    <<__Override>>
    protected function cache(): Repository {
        return $this->repository as nonnull;
    }

    private static async function database(): Awaitable<Connection> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await $db->execute(
            Sql::raw('CREATE TABLE cache (')->then(Sql::identifier('key'))
                ->then(Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, value MEDIUMTEXT NOT NULL, expiration BIGINT NOT NULL)',
                )),
        );
        await $db->execute(
            Sql::raw('CREATE TABLE cache_locks (')->then(Sql::identifier('key'))
                ->then(Sql::raw(
                    ' VARCHAR(255) NOT NULL PRIMARY KEY, owner VARCHAR(255) NOT NULL, expiration BIGINT NOT NULL)',
                )),
        );
        return $db;
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_database_cache_funnel_test(
): Awaitable<void> {
    await (new DatabaseCacheFunnelTest())->run();
}
