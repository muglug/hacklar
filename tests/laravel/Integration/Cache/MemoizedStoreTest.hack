namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type HH\Lib\Ref;
use type Illuminate\Cache\{
    ArrayStore,
    CacheManager,
    CacheStoreConfig,
    Repository,
    RepositoryEvent,
};
use type Illuminate\Cache\Events\{
    CacheEvent,
    CacheMissed,
    ForgettingKey,
    KeyForgotten,
    KeyWritten,
    RetrievingKey,
    RetrievingManyKeys,
    WritingKey,
};
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Cache\Store;
use type Illuminate\Contracts\Container\Container as ContainerContract;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Support\Defer\DeferredCallbackCollection;

/**
 * Port of laravel/framework tests/Integration/Cache/MemoizedStoreTest.php.
 *
 * Laravel runs these against Redis; memoization is store-independent, so
 * the Cache facade is a CacheManager whose default store is an array store
 * over a frozen Hacklar\Clock (freezeTime() and travel()). The array store
 * keeps integers as integers, so the counters read back as 1 and 2 where
 * Redis returns '1' and '2'. Cache::put([...]) and Cache::get([...]) are
 * putMany() and many(). Event::listen('*') is a listener on the manager's
 * typed cache event dispatcher. The global defer() collection is a
 * DeferredCallbackCollection passed to flexible(); the store that does not
 * support locks is MemoizedStoreTestNoLockStore, and its failure surfaces
 * from the deferred callback where Laravel reports it.
 *
 * Left out:
 * - test_memoized_driver_uses_underlying_drivers_prefix and
 *   test_memoized_keys_are_prefixed: they change the Redis store's prefix
 *   at runtime; the array store has no prefix (the memoized store's
 *   getPrefix() is checked against it instead).
 * - test_it_resets_cache_store_with_scoped_instances: the Hack container
 *   keys instances by type, so the manager keeps its memoized repositories
 *   itself rather than as scoped container instances; purge() resets the
 *   memoized and the live store together.
 */
final class MemoizedStoreTest extends TestCase {
    private Clock $clock;
    private CacheManager $cache;
    private Dispatcher<RepositoryEvent> $events;

    public function __construct() {
        $this->clock = new Clock();
        $this->events = new Dispatcher<RepositoryEvent>();
        $this->cache = new CacheManager(new Container());
    }

    <<__Override>>
    protected function setUp(): void {
        $this->clock = new Clock('UTC', 1000000);
        $this->events = new Dispatcher<RepositoryEvent>();
        $this->cache = new CacheManager(
            new Container(),
            shape(
                'default' => 'array',
                'stores' => dict[
                    'array' => shape('driver' => 'array'),
                    'no-lock' => shape('driver' => 'no-lock'),
                ],
            ),
            $this->events,
            $this->clock,
        );
    }

    public async function test_it_can_memoize_when_retrieving_single_value(
    ): Awaitable<void> {
        await $this->cache->store()->put('name', 'Tim', 60);

        self::assertSame('Tim', await $this->cache->store()->get('name'));
        self::assertSame('Tim', await $this->cache->memo()->get('name'));

        await $this->cache->store()->put('name', 'Taylor', 60);

        self::assertSame('Taylor', await $this->cache->store()->get('name'));
        self::assertSame('Tim', await $this->cache->memo()->get('name'));
    }

    public async function test_null_values_are_memoized_when_retrieving_single_value(
    ): Awaitable<void> {
        self::assertNull(await $this->cache->store()->get('name'));
        self::assertNull(await $this->cache->memo()->get('name'));

        await $this->cache->store()->put('name', 'Taylor', 60);

        self::assertSame('Taylor', await $this->cache->store()->get('name'));
        self::assertNull(await $this->cache->memo()->get('name'));
    }

    public async function test_it_can_memoize_when_retrieving_multiple_values(
    ): Awaitable<void> {
        $live = $this->cache->store();
        await $live->put('name.0', 'Tim', 60);
        await $live->put('name.1', 'Taylor', 60);

        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $this->cache->memo()->getMultiple(vec['name.0', 'name.1']),
        );

        await $live->put('name.0', 'MacDonald', 60);
        await $live->put('name.1', 'Otwell', 60);

        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $this->cache->memo()->getMultiple(vec['name.0', 'name.1']),
        );
    }

    public async function test_it_uses_correct_keys_for_getMultiple(
    ): Awaitable<void> {
        $data = dict[
            'a' => 'string-value',
            '1.1' => 'float-value',
            '1' => 'integer-value-as-string',
            '2' => 'integer-value',
        ];
        await $this->cache->store()->putMany($data);

        $memoValue = await $this->cache
            ->memo()
            ->many(vec['a', '1.1', '1', '2']);
        $cacheValue = await $this->cache
            ->store()
            ->many(vec['a', '1.1', '1', '2']);

        self::assertSame($data, $cacheValue);
        self::assertSame($cacheValue, $memoValue);

        // ensure correct on the second memoized retrieval
        self::assertSame(
            $cacheValue,
            await $this->cache->memo()->many(vec['a', '1.1', '1', '2']),
        );
    }

    public async function test_it_uses_correct_keys_for_getMultiple_with_empty_prefix(
    ): Awaitable<void> {
        self::assertSame('', $this->cache->memo()->getPrefix());

        $data = dict['1' => 'one', '0' => 'zero'];
        await $this->cache->store()->putMany($data);

        self::assertSame($data, await $this->cache
            ->memo()
            ->many(vec['1', '0']));
        // ensure correct on the second memoized retrieval
        self::assertSame($data, await $this->cache
            ->memo()
            ->many(vec['1', '0']));
    }

    public async function test_null_values_are_memoized_when_retrieving_multiple_values(
    ): Awaitable<void> {
        $live = $this->cache->store();
        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $this->cache->memo()->getMultiple(vec['name.0', 'name.1']),
        );

        await $live->put('name.0', 'MacDonald', 60);
        await $live->put('name.1', 'Otwell', 60);

        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $this->cache->memo()->getMultiple(vec['name.0', 'name.1']),
        );
    }

    public async function test_it_can_retrieve_already_memoized_and_not_yet_memoized_values_when_retrieving_multiple_values(
    ): Awaitable<void> {
        $live = $this->cache->store();
        await $live->put('name.0', 'Tim', 60);
        await $live->put('name.1', 'Taylor', 60);

        self::assertSame('Tim', await $live->get('name.0'));
        self::assertSame('Tim', await $this->cache->memo()->get('name.0'));

        await $live->put('name.0', 'MacDonald', 60);
        await $live->put('name.1', 'Otwell', 60);

        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Otwell'],
            await $this->cache->memo()->getMultiple(vec['name.0', 'name.1']),
        );
    }

    public async function test_put_forgets_memoized_value(): Awaitable<void> {
        $live = $this->cache->store();
        $memo = $this->cache->memo();
        await $live->putMany(dict['name.0' => 'Tim', 'name.1' => 'Taylor'], 60);

        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $live->many(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $memo->many(vec['name.0', 'name.1']),
        );

        await $memo->put('name.0', 'MacDonald');
        await $memo->put('name.1', 'Otwell');

        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $live->many(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $memo->many(vec['name.0', 'name.1']),
        );
    }

    public async function test_put_many_forgets_memoized_value(
    ): Awaitable<void> {
        $live = $this->cache->store();
        $memo = $this->cache->memo();
        await $memo->putMany(dict['name.0' => 'Tim', 'name.1' => 'Taylor'], 60);

        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $live->many(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $memo->many(vec['name.0', 'name.1']),
        );

        await $memo->putMany(dict['name.0' => 'MacDonald'], 60);

        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Taylor'],
            await $live->many(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Taylor'],
            await $memo->many(vec['name.0', 'name.1']),
        );
    }

    public async function test_increment_forgets_memoized_value(
    ): Awaitable<void> {
        await $this->cache->store()->put('count', 1, 60);

        self::assertSame(1, await $this->cache->store()->get('count'));
        self::assertSame(1, await $this->cache->memo()->get('count'));

        await $this->cache->memo()->increment('count');

        self::assertSame(2, await $this->cache->store()->get('count'));
        self::assertSame(2, await $this->cache->memo()->get('count'));
    }

    public async function test_decrement_forgets_memoized_value(
    ): Awaitable<void> {
        await $this->cache->store()->put('count', 1, 60);

        self::assertSame(1, await $this->cache->store()->get('count'));
        self::assertSame(1, await $this->cache->memo()->get('count'));

        await $this->cache->memo()->decrement('count');

        self::assertSame(0, await $this->cache->store()->get('count'));
        self::assertSame(0, await $this->cache->memo()->get('count'));
    }

    public async function test_forever_forgets_memoized_value(
    ): Awaitable<void> {
        await $this->cache->store()->put('name', 'Tim', 60);

        self::assertSame('Tim', await $this->cache->store()->get('name'));
        self::assertSame('Tim', await $this->cache->memo()->get('name'));

        await $this->cache->memo()->forever('name', 'Taylor');

        self::assertSame('Taylor', await $this->cache->store()->get('name'));
        self::assertSame('Taylor', await $this->cache->memo()->get('name'));
    }

    public async function test_forget_forgets_memoized_value(
    ): Awaitable<void> {
        await $this->cache->store()->put('name', 'Tim', 60);

        self::assertSame('Tim', await $this->cache->store()->get('name'));
        self::assertSame('Tim', await $this->cache->memo()->get('name'));

        await $this->cache->memo()->forget('name');

        self::assertNull(await $this->cache->store()->get('name'));
        self::assertNull(await $this->cache->memo()->get('name'));
    }

    public async function test_flush_forgets_memoized_value(): Awaitable<void> {
        $live = $this->cache->store();
        $memo = $this->cache->memo();
        await $live->putMany(dict['name.0' => 'Tim', 'name.1' => 'Taylor'], 60);

        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $memo->many(vec['name.0', 'name.1']),
        );

        await $memo->flush();

        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $live->many(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $memo->many(vec['name.0', 'name.1']),
        );
    }

    public async function test_it_dispatches_decorated_driver_events_only(
    ): Awaitable<void> {
        $events = new Ref(vec<CacheEvent>[]);
        $this->events->listen(async $event ==> {
            if ($event is CacheEvent) $events->value[] = $event;
            return null;
        });
        $memo = $this->cache->memo('array');

        await $memo->get('name');
        self::assertCount(2, $events->value);
        self::assertEvent(RetrievingKey::class, 'name', $events->value[0]);
        self::assertEvent(CacheMissed::class, 'name', $events->value[1]);
        await $memo->get('name');
        self::assertCount(2, $events->value);

        await $memo->many(vec['name']);
        self::assertCount(2, $events->value);

        await $memo->many(vec['name.0', 'name.1']);
        self::assertCount(5, $events->value);
        $many = $events->value[2];
        self::assertTrue($many is RetrievingManyKeys);
        self::assertSame('array', $many->storeName);
        self::assertSame(
            vec['name.0', 'name.1'],
            ($many as RetrievingManyKeys)->keys,
        );
        self::assertEvent(CacheMissed::class, 'name.0', $events->value[3]);
        self::assertEvent(CacheMissed::class, 'name.1', $events->value[4]);

        await $memo->many(vec['name.0', 'name.1']);
        self::assertCount(5, $events->value);

        await $memo->put('name', 'Tim', 1);
        self::assertCount(7, $events->value);
        self::assertEvent(WritingKey::class, 'name', $events->value[5]);
        self::assertEvent(KeyWritten::class, 'name', $events->value[6]);

        await $memo->putMany(dict['name.0' => 'Tim', 'name.1' => 'Taylor']);
        self::assertCount(11, $events->value);
        self::assertEvent(WritingKey::class, 'name.0', $events->value[7]);
        self::assertEvent(KeyWritten::class, 'name.0', $events->value[8]);
        self::assertEvent(WritingKey::class, 'name.1', $events->value[9]);
        self::assertEvent(KeyWritten::class, 'name.1', $events->value[10]);

        await $memo->increment('count');
        self::assertCount(11, $events->value);

        await $memo->decrement('count');
        self::assertCount(11, $events->value);

        await $memo->forever('name', 'Taylor');
        self::assertCount(13, $events->value);
        self::assertEvent(WritingKey::class, 'name', $events->value[11]);
        self::assertEvent(KeyWritten::class, 'name', $events->value[12]);

        await $memo->forget('name');
        self::assertCount(15, $events->value);
        self::assertEvent(ForgettingKey::class, 'name', $events->value[13]);
        self::assertEvent(KeyForgotten::class, 'name', $events->value[14]);

        await $memo->flush();
        self::assertCount(15, $events->value);
    }

    public async function test_it_throws_when_underlying_store_does_not_support_locks(
    ): Awaitable<void> {
        $live = $this->cache->store();
        $this->cache->extend(
            'no-lock',
            (ContainerContract $_, CacheStoreConfig $config) ==> $this->cache
                ->repository(
                    new MemoizedStoreTestNoLockStore($live->getStore()),
                    $config,
                ),
        );
        $defer = new DeferredCallbackCollection();
        await $live->flexible('key', tuple(10, 20), async () ==> 'value-1');

        $this->clock->advance(11);
        await $this->cache
            ->memo('no-lock')
            ->flexible(
                'key',
                tuple(10, 20),
                async () ==> 'value-2',
                null,
                $defer,
            );
        $refresh = $defer->first();

        self::assertNotNull($refresh);
        await self::assertThrowsAsync(
            \BadMethodCallException::class,
            async () ==> {
                await ($refresh as nonnull)();
            },
            'This cache store does not support locks.',
        );
        self::assertSame('value-1', await $live->get('key'));
    }

    public async function test_it_supports_with_flexible(): Awaitable<void> {
        $defer = new DeferredCallbackCollection();
        await $this->cache
            ->store()
            ->flexible('key', tuple(10, 20), async () ==> 'value-1');

        $this->clock->advance(11);
        await $this->cache
            ->memo()
            ->flexible(
                'key',
                tuple(10, 20),
                async () ==> 'value-2',
                null,
                $defer,
            );
        await $defer->invoke();

        self::assertSame('value-2', await $this->cache->store()->get('key'));
    }

    public function test_it_supports_restore_lock(): void {
        $owner = $this->cache->store()->lock('foo', 10)->owner();

        $restoredLock = $this->cache->memo()->restoreLock('foo', $owner);

        self::assertSame($owner, $restoredLock->owner());
    }

    private static function assertEvent(
        classname<CacheEvent> $class,
        string $key,
        CacheEvent $event,
    ): void {
        self::assertInstanceOf($class, $event);
        self::assertSame('array', $event->storeName);
        self::assertSame($key, $event->key);
    }
}

// A store that forwards to the array store but provides no locks.
final class MemoizedStoreTestNoLockStore implements Store {
    public function __construct(private Store $store) {}

    public function get(string $key): Awaitable<mixed> {
        return $this->store->get($key);
    }

    public function many(vec<string> $keys): Awaitable<dict<string, mixed>> {
        return $this->store->many($keys);
    }

    public function put(
        string $key,
        mixed $value,
        int $seconds,
    ): Awaitable<bool> {
        return $this->store->put($key, $value, $seconds);
    }

    public function putMany(
        dict<string, mixed> $values,
        int $seconds,
    ): Awaitable<bool> {
        return $this->store->putMany($values, $seconds);
    }

    public function increment(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->store->increment($key, $value);
    }

    public function decrement(
        string $key,
        int $value = 1,
    ): Awaitable<\Hacklar\CacheCounter> {
        return $this->store->decrement($key, $value);
    }

    public function forever(string $key, mixed $value): Awaitable<bool> {
        return $this->store->forever($key, $value);
    }

    public function forget(string $key): Awaitable<bool> {
        return $this->store->forget($key);
    }

    public function touch(string $key, int $seconds): Awaitable<bool> {
        return $this->store->touch($key, $seconds);
    }

    public function flush(): Awaitable<bool> {
        return $this->store->flush();
    }

    public function getPrefix(): string {
        return $this->store->getPrefix();
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_memoized_store_test(
): Awaitable<void> {
    await (new MemoizedStoreTest())->run();
}
