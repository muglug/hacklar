namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, FileStore, Repository, RepositoryEvent};
use type Illuminate\Cache\Events\KeyWritten;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Support\Defer\DeferredCallbackCollection;

enum IntegrationRepositoryTestCacheKey: string as string {
    FOO = 'foo';
    BAR = 'bar';
    BAZ = 'baz';
    QUX = 'qux';
}

/**
 * Port of laravel/framework tests/Integration/Cache/RepositoryTest.php.
 *
 * Cache::driver('array') and Cache::driver('file') become repositories over
 * an ArrayStore and a FileStore sharing a Hacklar\Clock, which stands in for
 * Carbon::setTestNow, freezeTime() and travel(). The global defer()
 * collection is a DeferredCallbackCollection passed to flexible(), as the
 * Hack Repository takes the request's collection rather than a global one.
 * defer()->first()() is first() awaited. The enum keys are a Hack enum
 * declared `as string`, so they are passed as the keys themselves.
 *
 * Left out:
 * - testItImplicitlyClearsTtlKeysFromDatabaseCache: the database cache is
 *   covered by the Database test ports.
 * - testItCanAlwaysDefer: Hack deferred callbacks have no "always" flag; a
 *   callback that must run regardless goes on the request's after-response
 *   callbacks (see InvokeDeferredCallbacks).
 */
final class RepositoryTest extends TestCase {
    private Clock $clock;

    public function __construct() {
        $this->clock = new Clock();
    }

    <<__Override>>
    protected function setUp(): void {
        $this->clock = new Clock();
        $this->clock->setTestNow(new \DateTimeImmutable(
            '2000-01-01 00:00:00',
            new \DateTimeZone('UTC'),
        ));
    }

    private function arrayCache(): Repository {
        return new Repository(
            new ArrayStore(false, $this->clock),
            shape('store' => 'array'),
            $this->clock,
        );
    }

    public async function testStaleWhileRevalidate(): Awaitable<void> {
        $cache = $this->arrayCache();
        $defer = new DeferredCallbackCollection();
        $count = new \HH\Lib\Ref(0);
        $callback = async () ==> {
            $count->value++;
            return $count->value;
        };
        $created = Repository::FLEXIBLE_CREATED_KEY_PREFIX.'foo';

        // Cache is empty. The value should be populated...
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(1, $value);
        self::assertCount(0, $defer);
        self::assertSame(1, await $cache->get('foo'));
        self::assertSame(946684800, await $cache->get($created));

        // Cache is fresh. The value should be retrieved from the cache...
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(1, $value);
        self::assertCount(0, $defer);
        self::assertSame(1, await $cache->get('foo'));
        self::assertSame(946684800, await $cache->get($created));

        $this->clock->advance(11);

        // Cache is now "stale". The stored value is used and a refresh is
        // deferred.
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(1, $value);
        self::assertCount(1, $defer);
        self::assertSame(1, await $cache->get('foo'));
        self::assertSame(946684800, await $cache->get($created));

        // Hitting it again does not queue a second refresh.
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(1, $value);
        self::assertCount(1, $defer);
        self::assertSame(1, await $cache->get('foo'));
        self::assertSame(946684800, await $cache->get($created));

        // The end of the request runs the deferred refresh.
        await $defer->invoke();
        self::assertCount(0, $defer);
        self::assertSame(2, await $cache->get('foo'));
        self::assertSame(946684811, await $cache->get($created));

        // Now the cache is fresh again...
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(2, $value);
        self::assertCount(0, $defer);
        self::assertSame(2, await $cache->get('foo'));
        self::assertSame(946684811, await $cache->get($created));

        // Beyond the stale TTL the values have left the cache.
        $this->clock->advance(21);
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(3, $value);
        self::assertCount(0, $defer);
        self::assertSame(3, await $cache->get('foo'));
        self::assertSame(946684832, await $cache->get($created));

        $this->clock->advance(11);
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(3, $value);
        self::assertCount(1, $defer);
        self::assertSame(3, await $cache->get('foo'));
        self::assertSame(946684832, await $cache->get($created));

        // Holding the lock ourselves stops the deferred refresh.
        $lock = $cache->lock('illuminate:cache:flexible:lock:foo');
        self::assertTrue(await $lock->acquire());
        $first = $defer->first();
        invariant($first is nonnull, 'A refresh is deferred.');
        await $first();
        self::assertCount(1, $defer);
        self::assertSame(3, await $cache->get('foo'));
        self::assertSame(946684832, await $cache->get($created));
        self::assertTrue(await $lock->release());

        // With the lock released the deferred refresh runs.
        await $defer->invoke();
        self::assertCount(0, $defer);
        self::assertSame(4, await $cache->get('foo'));
        self::assertSame(946684843, await $cache->get($created));

        // Another process refreshing first means the deferred callback
        // leaves the value alone.
        $this->clock->advance(11);
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(4, $value);
        self::assertCount(1, $defer);
        self::assertSame(4, await $cache->get('foo'));
        self::assertSame(946684843, await $cache->get($created));

        await $cache->putMany(dict['foo' => 99, $created => 946684863]);

        await $defer->invoke();
        $value = await $cache->flexible(
            'foo',
            tuple(10, 20),
            $callback,
            null,
            $defer,
        );
        self::assertSame(99, $value);
        self::assertCount(0, $defer);
        self::assertSame(99, await $cache->get('foo'));
        self::assertSame(946684863, await $cache->get($created));
    }

    public async function testItHandlesStrayTtlKeyAfterMainKeyIsForgotten(
    ): Awaitable<void> {
        $cache = $this->arrayCache();
        $count = new \HH\Lib\Ref(0);

        $value = await $cache->flexible(
            'count',
            tuple(5, 10),
            async () ==> {
                $count->value = 1;
                return $count->value;
            },
        );
        self::assertSame(1, $value);
        self::assertSame(1, $count->value);

        await $cache->forget('count');

        $value = await $cache->flexible(
            'count',
            tuple(5, 10),
            async () ==> {
                $count->value = 2;
                return $count->value;
            },
        );
        self::assertSame(2, $value);
        self::assertSame(2, $count->value);
    }

    public async function testItImplicitlyClearsTtlKeysFromFileDriver(
    ): Awaitable<void> {
        $directory = \sys_get_temp_dir().
            '/laravel-repository-test-'.
            \bin2hex(\random_bytes(6));
        $store =
            new FileStore(new Filesystem(), $directory, null, $this->clock);
        $cache = new Repository($store, shape('store' => 'file'), $this->clock);
        $created = Repository::FLEXIBLE_CREATED_KEY_PREFIX.'count';
        try {
            await $cache->flexible('count', tuple(5, 10), async () ==> 1);

            self::assertTrue(await $cache->has('count'));
            self::assertTrue(await $cache->has($created));

            await $cache->forget('count');

            self::assertFalse(
                $store->getFilesystem()->exists($store->path('count')),
            );
            self::assertFalse(
                $store->getFilesystem()->exists($store->path($created)),
            );
            self::assertTrue(await $cache->missing('count'));
            self::assertTrue(await $cache->missing($created));

            await $cache->flexible('count', tuple(5, 10), async () ==> 1);

            self::assertTrue(await $cache->has('count'));
            self::assertTrue(await $cache->has($created));

            $this->clock->advance(20);

            self::assertTrue(await $cache->missing('count'));
            self::assertFalse(
                $store->getFilesystem()->exists($store->path('count')),
            );
            self::assertFalse(
                $store->getFilesystem()->exists($store->path($created)),
            );
            self::assertTrue(await $cache->missing($created));
        } finally {
            (new Filesystem())->deleteDirectory($directory);
        }
    }

    public async function testItRoundsDateTimeValuesToAccountForTimePassedDuringScriptExecution(
    ): Awaitable<void> {
        // Time is not frozen: the TTL is a time one second ahead.
        $clock = new Clock();
        $cache = new Repository(
            new ArrayStore(false, $clock),
            shape('store' => 'array'),
            $clock,
        );
        $events = new \HH\Lib\Ref(vec<KeyWritten>[]);
        $dispatcher = new Dispatcher<RepositoryEvent>();
        $dispatcher->listen(async (RepositoryEvent $event) ==> {
            if ($event is KeyWritten) $events->value[] = $event;
        });
        $cache->setEventDispatcher($dispatcher);

        $result =
            await $cache->put('foo', 'bar', $clock->now()->modify('+1 second'));

        self::assertTrue($result);
        self::assertCount(1, $events->value);
        self::assertSame('foo', $events->value[0]->key);
        self::assertSame(1, $events->value[0]->seconds);
    }

    public async function testWorksWithEnumKey(): Awaitable<void> {
        $cache = $this->arrayCache();

        // put / get / has / missing
        await $cache->put(IntegrationRepositoryTestCacheKey::FOO, 'value');
        self::assertSame(
            'value',
            await $cache->get(IntegrationRepositoryTestCacheKey::FOO),
        );
        self::assertSame(
            dict['foo' => 'value', 'bar' => null],
            await $cache->many(vec[
                IntegrationRepositoryTestCacheKey::FOO,
                IntegrationRepositoryTestCacheKey::BAR,
            ]),
        );
        self::assertTrue(
            await $cache->has(IntegrationRepositoryTestCacheKey::FOO),
        );
        self::assertFalse(
            await $cache->missing(IntegrationRepositoryTestCacheKey::FOO),
        );

        // pull
        self::assertSame(
            'value',
            await $cache->pull(IntegrationRepositoryTestCacheKey::FOO),
        );
        self::assertNull(
            await $cache->get(IntegrationRepositoryTestCacheKey::FOO),
        );

        // add
        self::assertTrue(await $cache->add(
            IntegrationRepositoryTestCacheKey::FOO,
            'added',
            3600,
        ));
        self::assertFalse(await $cache->add(
            IntegrationRepositoryTestCacheKey::FOO,
            'duplicate',
            3600,
        ));
        self::assertSame(
            'added',
            await $cache->get(IntegrationRepositoryTestCacheKey::FOO),
        );

        // forever
        await $cache->forever(
            IntegrationRepositoryTestCacheKey::BAR,
            'forever',
        );
        self::assertSame(
            'forever',
            await $cache->get(IntegrationRepositoryTestCacheKey::BAR),
        );

        // remember / rememberForever / sear
        self::assertSame(
            'remember',
            await $cache->remember(
                IntegrationRepositoryTestCacheKey::BAZ,
                3600,
                async () ==> 'remember',
            ),
        );
        self::assertSame(
            'forever',
            await $cache->rememberForever(
                IntegrationRepositoryTestCacheKey::QUX,
                async () ==> 'forever',
            ),
        );
        self::assertSame(
            'forever',
            await $cache->sear(
                IntegrationRepositoryTestCacheKey::QUX,
                async () ==> 'ignored',
            ),
        );

        // increment / decrement
        await $cache->put(IntegrationRepositoryTestCacheKey::FOO, 5);
        self::assertSame(
            6,
            await $cache->increment(IntegrationRepositoryTestCacheKey::FOO),
        );
        self::assertSame(
            5,
            await $cache->decrement(IntegrationRepositoryTestCacheKey::FOO),
        );

        // forget
        await $cache->put(IntegrationRepositoryTestCacheKey::FOO, 'x');
        self::assertTrue(
            await $cache->forget(IntegrationRepositoryTestCacheKey::FOO),
        );
        self::assertNull(
            await $cache->get(IntegrationRepositoryTestCacheKey::FOO),
        );

        // flexible / withoutOverlapping
        self::assertSame(
            'flexible',
            await $cache->flexible(
                IntegrationRepositoryTestCacheKey::FOO,
                tuple(5, 10),
                async () ==> 'flexible',
            ),
        );
        self::assertSame(
            'overlapping',
            await $cache->withoutOverlapping(
                IntegrationRepositoryTestCacheKey::FOO,
                async () ==> 'overlapping',
            ),
        );

        // many / getMultiple
        await $cache->clear();
        self::assertSame(
            dict['foo' => null, 'bar' => null, 'baz' => null],
            await $cache->many(vec[
                IntegrationRepositoryTestCacheKey::FOO,
                IntegrationRepositoryTestCacheKey::BAR,
                IntegrationRepositoryTestCacheKey::BAZ,
            ]),
        );
        self::assertSame(
            dict['foo' => 'default', 'qux' => 'default'],
            await $cache->getMultiple(
                vec[
                    IntegrationRepositoryTestCacheKey::FOO,
                    IntegrationRepositoryTestCacheKey::QUX,
                ],
                'default',
            ),
        );
    }

    public async function testFlexibleDeferLabelIsScopedToTagGroup(
    ): Awaitable<void> {
        $defer = new DeferredCallbackCollection();
        $users = $this->arrayCache()->tags(vec['users']);
        $posts = $this->arrayCache()->tags(vec['posts']);

        await $users->flexible(
            'profile',
            tuple(10, 20),
            async () ==> 'users',
            null,
            $defer,
        );
        await $posts->flexible(
            'profile',
            tuple(10, 20),
            async () ==> 'posts',
            null,
            $defer,
        );
        self::assertCount(0, $defer);

        $this->clock->advance(11);

        await $users->flexible(
            'profile',
            tuple(10, 20),
            async () ==> 'users-refreshed',
            null,
            $defer,
        );
        await $posts->flexible(
            'profile',
            tuple(10, 20),
            async () ==> 'posts-refreshed',
            null,
            $defer,
        );

        // Each tagged cache registers its own deferred refresh.
        self::assertCount(2, $defer);

        await $defer->invoke();

        self::assertSame('users-refreshed', await $users->get('profile'));
        self::assertSame('posts-refreshed', await $posts->get('profile'));
    }

    public async function testFlexibleLockIsScopedToTagGroup(
    ): Awaitable<void> {
        $defer = new DeferredCallbackCollection();
        $store = $this->arrayCache();
        $users = $store->tags(vec['users']);
        $posts = $store->tags(vec['posts']);

        await $users->flexible(
            'profile',
            tuple(10, 20),
            async () ==> 'users',
            null,
            $defer,
        );
        await $posts->flexible(
            'profile',
            tuple(10, 20),
            async () ==> 'posts',
            null,
            $defer,
        );

        $this->clock->advance(11);

        await $users->flexible(
            'profile',
            tuple(10, 20),
            async () ==> 'users-refreshed',
            null,
            $defer,
        );
        await $posts->flexible(
            'profile',
            tuple(10, 20),
            async () ==> 'posts-refreshed',
            null,
            $defer,
        );
        self::assertCount(2, $defer);

        $usersLockKey = 'illuminate:cache:flexible:lock:'.
            (await $users->taggedItemKey('profile'));
        $usersLock = $store->lock($usersLockKey);
        self::assertTrue(await $usersLock->acquire());

        await $defer->invoke();

        // The users refresh was skipped because its lock was held.
        self::assertSame('users', await $users->get('profile'));
        // The posts refresh ran because its lock key is different.
        self::assertSame('posts-refreshed', await $posts->get('profile'));

        await $usersLock->release();
    }
}

<<__EntryPoint>>
async function laravel_integration_cache_repository_test(): Awaitable<void> {
    await (new RepositoryTest())->run();
}
