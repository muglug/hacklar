namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{CacheManager, RepositoryEvent};
use type Illuminate\Cache\Events\CacheFailedOver;
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;

final class FailoverStoreTestCantSerialize {
    public static bool $throwException = true;

    public function __sleep(): vec<string> {
        if (self::$throwException) {
            throw new \Exception('You cannot serialize this.');
        }
        return vec[];
    }
}

/**
 * Port of laravel/framework tests/Integration/Cache/FailoverStoreTest.php.
 *
 * The cache config is the CacheManager's typed config, and Event::fake()
 * is a listener on the manager's Dispatcher<RepositoryEvent> recording the
 * CacheFailedOver events. HHVM serializes objects through __sleep, which
 * stands in for __serialize to make the serializing array store fail.
 */
final class FailoverStoreTest extends TestCase {
    public async function testFailoverCacheDispatchesEventOnlyOnce(
    ): Awaitable<void> {
        FailoverStoreTestCantSerialize::$throwException = true;
        $events = new Dispatcher<RepositoryEvent>();
        $failedOver = new \HH\Lib\Ref(vec<CacheFailedOver>[]);
        $events->listen(async (RepositoryEvent $event) ==> {
            if ($event is CacheFailedOver) $failedOver->value[] = $event;
        });
        $cache = new CacheManager(
            new Container(),
            shape(
                'default' => 'failover',
                'stores' => dict[
                    'array' => shape('driver' => 'array', 'serialize' => false),
                    'failing_array' => shape(
                        'driver' => 'array',
                        'serialize' => true,
                    ),
                    'failover' => shape(
                        'driver' => 'failover',
                        'stores' => vec['failing_array', 'array'],
                    ),
                ],
            ),
            $events,
        );

        await $cache->store()
            ->put('irrelevant', new FailoverStoreTestCantSerialize());

        self::assertCount(1, $failedOver->value);
        self::assertSame('failing_array', $failedOver->value[0]->storeName);
        self::assertInstanceOf(
            FailoverStoreTestCantSerialize::class,
            await $cache->store('array')->get('irrelevant'),
        );

        await $cache->store()
            ->put('irrelevant2', new FailoverStoreTestCantSerialize());
        self::assertCount(1, $failedOver->value);
        FailoverStoreTestCantSerialize::$throwException = false;
        await $cache->store()
            ->put('irrelevant3', new FailoverStoreTestCantSerialize());
        self::assertCount(1, $failedOver->value);
        FailoverStoreTestCantSerialize::$throwException = true;
        await $cache->store()
            ->put('irrelevant4', new FailoverStoreTestCantSerialize());
        self::assertCount(2, $failedOver->value);
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_failover_store_test(
): Awaitable<void> {
    await (new FailoverStoreTest())->run();
}
