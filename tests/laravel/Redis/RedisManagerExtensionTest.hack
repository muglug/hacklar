namespace Hacklar\Test\Laravel\Redis;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Redis\Connections\Connection;
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Redis/RedisManagerExtensionTest.php.
 *
 * Laravel's extend() registers a connector for a driver; here it registers
 * a creator for a connection name, so the custom "connector" is a creator
 * returning a known Connection, and resolve() is checked to return it.
 * No connection is opened.
 * Left out: testParseConnectionConfigurationForCluster (the manager does
 * not parse the database.redis config; RedisServiceProvider does) and
 * testPurgeAcceptsUnitEnum (connection names are strings; purge() is
 * covered with a string name).
 */
final class RedisManagerExtensionTest extends TestCase {
    private ?RedisManager $redis = null;
    private ?Connection $single = null;
    private ?Connection $cluster = null;

    <<__Override>>
    protected function setUp(): void {
        $single = new Connection('some-host', 6379, '', '', 5, '');
        $cluster = new Connection('some-host', 6380, '', '', 0, '');
        $this->single = $single;
        $this->cluster = $cluster;
        $this->redis = (
            new RedisManager(new Connection('127.0.0.1', 6379, '', '', 0, ''))
        )
            ->extend('custom', () ==> $single)
            ->extend('my-cluster', () ==> $cluster);
    }

    private function redis(): RedisManager {
        return $this->redis as nonnull;
    }

    public function testUsingCustomRedisConnectorWithSingleRedisInstance(
    ): void {
        self::assertSame($this->single, $this->redis()->resolve('custom'));
        self::assertSame('custom', ($this->single as nonnull)->getName());
    }

    public function testUsingCustomRedisConnectorWithRedisClusterInstance(
    ): void {
        self::assertSame($this->cluster, $this->redis()->resolve('my-cluster'));
    }

    public function testPurgeForgetsCreatedConnections(): void {
        $redis = $this->redis();
        $redis->connection('custom');
        self::assertCount(2, $redis->connections());
        $redis->purge('custom');
        self::assertCount(1, $redis->connections());
    }

    public function testUnknownConnectionThrows(): void {
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $this->redis()->connection('missing'),
            'Redis connection [missing] not configured.',
        );
    }
}

<<__EntryPoint>>
async function laravel_redis_redis_manager_extension_test(): Awaitable<void> {
    await (new RedisManagerExtensionTest())->run();
}
