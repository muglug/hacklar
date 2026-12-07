namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{
    ArrayStore,
    CacheConfig,
    CacheManager,
    NullStore,
    Repository,
    RepositoryEvent,
};
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Cache/CacheManagerTest.php.
 *
 * The manager takes the cache config as a typed shape and its event
 * dispatcher as a constructor argument, since a generic Dispatcher cannot
 * be resolved from the container by type; tests that bind a Dispatcher in
 * the container pass one to the manager instead, and setDefaultDriver is
 * read back through getDefaultDriver. Custom creators receive the
 * container and the store config and return a Repository. testForgetDriver
 * counts creator calls in place of the passthru double's resolve()
 * expectations. The store-name enum is a Hack enum declared `as string`.
 *
 * Left out:
 * - testCustomDriverClosureBoundObjectIsCacheManager: Hack closures cannot
 *   be bound to the manager, and creators return repositories.
 * - testInvokableObjectDriverClosure: Hack objects cannot be invoked.
 * - testItCanCreateStorageDriver: the storage driver is not ported.
 */
final class CacheManagerTest extends TestCase {
    public function testCustomDriverStaticClosure(): void {
        $manager = new CacheManager(
            new Container(),
            shape('stores' => dict['custom' => shape('driver' => 'custom')]),
        );

        $driver = new Repository(new ArrayStore());

        $manager->extend('custom', ($_app, $_config) ==> $driver);
        self::assertSame($driver, $manager->store('custom'));
    }

    public function test_custom_driver_overrides_internal_drivers(): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape('stores' => dict['my_store' => shape('driver' => 'array')]),
        );

        $myArrayDriver = new Repository(new NullStore());
        $cacheManager->extend('array', ($_app, $_config) ==> $myArrayDriver);

        $driver = $cacheManager->store('my_store');

        self::assertSame($myArrayDriver, $driver);
    }

    public function testItCanBuildRepositories(): void {
        $cacheManager = new CacheManager(new Container());

        $arrayCache = $cacheManager->build(shape('driver' => 'array'));
        $nullCache = $cacheManager->build(shape('driver' => 'null'));

        self::assertInstanceOf(ArrayStore::class, $arrayCache->getStore());
        self::assertInstanceOf(NullStore::class, $nullCache->getStore());
    }

    public function testItMakesRepositoryWhenContainerHasNoDispatcher(): void {
        $config = shape(
            'stores' => dict['my_store' => shape('driver' => 'array')],
        );

        $cacheManager = new CacheManager(new Container(), $config);
        $theStore = new NullStore();
        $repo = $cacheManager->repository($theStore);

        self::assertNull($repo->getEventDispatcher());
        self::assertSame($theStore, $repo->getStore());

        $cacheManager = new CacheManager(
            new Container(),
            $config,
            new Dispatcher<RepositoryEvent>(),
        );
        $repo = $cacheManager->repository(new NullStore());
        // A manager with a dispatcher gives it to the repositories it makes.
        self::assertNotNull($repo->getEventDispatcher());
    }

    public function testItRefreshesDispatcherOnAllStores(): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape(
                'stores' => dict[
                    'store_1' => shape('driver' => 'array'),
                    'store_2' => shape('driver' => 'array'),
                ],
            ),
        );
        $repo1 = $cacheManager->store('store_1');
        $repo2 = $cacheManager->store('store_2');

        self::assertNull($repo1->getEventDispatcher());
        self::assertNull($repo2->getEventDispatcher());

        $dispatcher = new Dispatcher<RepositoryEvent>();

        $cacheManager->refreshEventDispatcher($dispatcher);

        self::assertNotSame($repo1, $repo2);
        self::assertSame($dispatcher, $repo1->getEventDispatcher());
        self::assertSame($dispatcher, $repo2->getEventDispatcher());
    }

    public function testItSetsDefaultDriverChangesGlobalConfig(): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape(
                'default' => 'store_1',
                'stores' => dict[
                    'store_1' => shape('driver' => 'array'),
                    'store_2' => shape('driver' => 'array'),
                ],
            ),
        );

        $cacheManager->setDefaultDriver('><((((@>');

        self::assertSame('><((((@>', $cacheManager->getDefaultDriver());
    }

    public function testItPurgesMemoizedStoreObjects(): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape(
                'stores' => dict[
                    'store_1' => shape('driver' => 'array'),
                    'store_2' => shape('driver' => 'null'),
                ],
            ),
        );

        $repo1 = $cacheManager->store('store_1');
        $repo2 = $cacheManager->store('store_1');

        $repo3 = $cacheManager->store('store_2');
        $repo4 = $cacheManager->store('store_2');
        $repo5 = $cacheManager->store('store_2');

        self::assertSame($repo1, $repo2);
        self::assertSame($repo3, $repo4);
        self::assertSame($repo3, $repo5);
        self::assertNotSame($repo1, $repo5);

        $cacheManager->purge('store_1');

        // Make sure a now object is built this time.
        $repo6 = $cacheManager->store('store_1');
        self::assertNotSame($repo1, $repo6);

        // Make sure Purge does not delete all objects.
        $repo7 = $cacheManager->store('store_2');
        self::assertSame($repo3, $repo7);
    }

    public function testForgetDriver(): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape(
                'default' => 'array',
                'stores' => dict['array' => shape('driver' => 'array')],
            ),
        );
        $resolved = new \HH\Lib\Ref(0);
        $cacheManager->extend('array', ($_app, $_config) ==> {
            $resolved->value++;
            return new Repository(new ArrayStore());
        });

        foreach (vec['array', vec['array'], null] as $option) {
            $cacheManager->store('array');
            $cacheManager->store('array');
            $cacheManager->forgetDriver($option);
            $cacheManager->store('array');
            $cacheManager->store('array');
        }

        self::assertSame(4, $resolved->value);
    }

    public async function testForgetDriverForgets(): Awaitable<void> {
        $cacheManager = new CacheManager(
            new Container(),
            shape('stores' => dict['forget' => shape('driver' => 'forget')]),
        );
        $cacheManager->extend(
            'forget',
            ($_app, $_config) ==> new Repository(new ArrayStore()),
        );

        await $cacheManager->store('forget')->forever('foo', 'bar');
        self::assertSame(
            'bar',
            await $cacheManager->store('forget')->get('foo'),
        );
        $cacheManager->forgetDriver('forget');
        self::assertNull(await $cacheManager->store('forget')->get('foo'));
    }

    public function testThrowExceptionWhenUnknownDriverIsUsed(): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape(
                'stores' => dict[
                    'my_store' => shape('driver' => 'unknown_taxi_driver'),
                ],
            ),
        );

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $cacheManager->store('my_store'),
            'Driver [unknown_taxi_driver] is not supported.',
        );
    }

    public function testThrowExceptionWhenUnknownStoreIsUsed(): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape('stores' => dict['my_store' => shape('driver' => 'array')]),
        );

        self::assertThrows(
            \InvalidArgumentException::class,
            () ==> $cacheManager->store('alien_store'),
            'Cache store [alien_store] is not defined.',
        );
    }

    public function testMakesRepositoryWithoutDispatcherWhenEventsDisabled(
    ): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape(
                'stores' => dict[
                    'my_store' => shape('driver' => 'array'),
                    'my_store_without_events' => shape(
                        'driver' => 'array',
                        'events' => false,
                    ),
                ],
            ),
            new Dispatcher<RepositoryEvent>(),
        );

        // The repository will have an event dispatcher
        $repo = $cacheManager->store('my_store');
        self::assertNotNull($repo->getEventDispatcher());

        // This repository will not have an event dispatcher as 'with_events' is false
        $repoWithoutEvents = $cacheManager->store('my_store_without_events');
        self::assertNull($repoWithoutEvents->getEventDispatcher());
    }

    public function testEnumStoreCanBeResolved(): void {
        $cacheManager = new CacheManager(new Container(), self::arrayConfig());

        $store = $cacheManager->store(CacheStoreName::ArrayStore);

        self::assertInstanceOf(ArrayStore::class, $store->getStore());
        self::assertSame(
            $store,
            $cacheManager->store(CacheStoreName::ArrayStore),
        );
    }

    public function testEnumDriverCanBeResolved(): void {
        $cacheManager = new CacheManager(new Container(), self::arrayConfig());

        $store = $cacheManager->driver(CacheStoreName::ArrayStore);

        self::assertInstanceOf(ArrayStore::class, $store->getStore());
    }

    public function testForgetDriverAcceptsEnum(): void {
        $cacheManager = new CacheManager(new Container(), self::arrayConfig());

        $repo1 = $cacheManager->store(CacheStoreName::ArrayStore);
        $cacheManager->forgetDriver(CacheStoreName::ArrayStore);
        $repo2 = $cacheManager->store(CacheStoreName::ArrayStore);

        self::assertNotSame($repo1, $repo2);
    }

    public function testPurgeAcceptsEnum(): void {
        $cacheManager = new CacheManager(new Container(), self::arrayConfig());

        $repo1 = $cacheManager->store(CacheStoreName::ArrayStore);
        $cacheManager->purge(CacheStoreName::ArrayStore);
        $repo2 = $cacheManager->store(CacheStoreName::ArrayStore);

        self::assertNotSame($repo1, $repo2);
    }

    public function testSetDefaultDriverAcceptsEnum(): void {
        $cacheManager = new CacheManager(
            new Container(),
            shape('default' => 'old', 'stores' => dict[]),
        );

        $cacheManager->setDefaultDriver(CacheStoreName::ArrayStore);

        self::assertSame('array', $cacheManager->getDefaultDriver());
    }

    private static function arrayConfig(): CacheConfig {
        return shape('stores' => dict['array' => shape('driver' => 'array')]);
    }
}

enum CacheStoreName: string as string {
    ArrayStore = 'array';
}

<<__EntryPoint>>
async function laravel_cache_cache_manager_test(): Awaitable<void> {
    await (new CacheManagerTest())->run();
}
