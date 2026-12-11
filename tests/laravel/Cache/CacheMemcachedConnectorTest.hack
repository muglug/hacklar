namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\MemcachedConnector;

// The connector with createMemcachedInstance() returning a FakeMemcached,
// recording the connection id it was asked for.
final class FakeMemcachedConnector extends MemcachedConnector {
    public vec<?string> $connectionIds = vec[];

    public function __construct(public FakeMemcached $memcached) {}

    <<__Override>>
    protected function createMemcachedInstance(
        ?string $connectionId,
    ): \Memcached {
        $this->connectionIds[] = $connectionId;
        return $this->memcached;
    }
}

/**
 * Port of laravel/framework tests/Cache/CacheMemcachedConnectorTest.php.
 *
 * Hack-forced differences:
 * - The PHPUnit connector and Memcached mocks are a connector subclass
 *   returning a FakeMemcached.
 * - HHVM's extension has no setOptions(), so each option is set with
 *   setOption().
 * - HHVM's extension has no SASL support, so
 *   testServersAreAddedCorrectlyWithSaslCredentials checks that
 *   credentials are rejected (upstream skips it without SASL support).
 */
final class CacheMemcachedConnectorTest extends TestCase {
    private static function servers(): vec<\Illuminate\Cache\MemcachedServer> {
        return
            vec[shape('host' => 'localhost', 'port' => 11211, 'weight' => 100)];
    }

    public function testServersAreAddedCorrectly(): void {
        $connector = new FakeMemcachedConnector(new FakeMemcached());
        $result = $connector->connect(self::servers());
        self::assertSame($connector->memcached, $result);
        self::assertSame(
            vec[vec['localhost', 11211, 100]],
            $connector->memcached->called('addServer'),
        );
        self::assertSame(vec[null], $connector->connectionIds);
    }

    public function testServersAreAddedCorrectlyWithPersistentConnection(
    ): void {
        $connector = new FakeMemcachedConnector(new FakeMemcached());
        $result =
            $connector->connect(self::servers(), 'persistent_connection_id');
        self::assertSame($connector->memcached, $result);
        self::assertSame(
            vec['persistent_connection_id'],
            $connector->connectionIds,
        );
    }

    public function testServersAreAddedCorrectlyWithValidOptions(): void {
        $connector = new FakeMemcachedConnector(new FakeMemcached());
        $result = $connector->connect(self::servers(), null, dict[
            \Memcached::OPT_NO_BLOCK => true,
            \Memcached::OPT_CONNECT_TIMEOUT => 2000,
        ]);
        self::assertSame($connector->memcached, $result);
        self::assertSame(
            vec[
                vec[\Memcached::OPT_NO_BLOCK, true],
                vec[\Memcached::OPT_CONNECT_TIMEOUT, 2000],
            ],
            $connector->memcached->called('setOption'),
        );
    }

    public function testServersAreAddedCorrectlyWithSaslCredentials(): void {
        $connector = new FakeMemcachedConnector(new FakeMemcached());
        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $connector->connect(
                self::servers(),
                null,
                dict[],
                vec['foo', 'bar'],
            ),
        );
    }

    public function testServersAreNotAddedAgainToAPersistentConnection(): void {
        $memcached = new FakeMemcached();
        $memcached->serverList = vec[dict['host' => 'localhost']];
        $connector = new FakeMemcachedConnector($memcached);
        $connector->connect(self::servers(), 'persistent_connection_id');
        self::assertSame(vec[], $memcached->called('addServer'));
    }
}

<<__EntryPoint>>
async function laravel_cache_memcached_connector_test(): Awaitable<void> {
    await (new CacheMemcachedConnectorTest())->run();
}
