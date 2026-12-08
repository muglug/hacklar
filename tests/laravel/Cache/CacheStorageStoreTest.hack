namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Clock;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{Repository, StorageStore};
use type Illuminate\Filesystem\{Filesystem, LocalFilesystemAdapter};

/**
 * Port of laravel/framework tests/Cache/CacheStorageStoreTest.php.
 *
 * Hack differences:
 * - The disk is a LocalFilesystemAdapter over a temporary directory where
 *   upstream uses its ArrayFilesystem fixture.
 * - Time is a frozen Hacklar\Clock passed to the store, moved with
 *   setTestNow(), where upstream uses Carbon::setTestNow().
 *
 * Nothing is left out.
 */
final class CacheStorageStoreTest extends TestCase {
    private string $root = '';
    private ?LocalFilesystemAdapter $disk = null;

    <<__Override>>
    protected function setUp(): void {
        $this->root = \sys_get_temp_dir().
            '/hacklar-storage-store-'.
            \bin2hex(\random_bytes(6));
        \mkdir($this->root, 0777, true);
        $this->disk = new LocalFilesystemAdapter($this->root);
    }

    <<__Override>>
    protected function tearDown(): void {
        (new Filesystem())->deleteDirectory($this->root);
    }

    private function disk(): LocalFilesystemAdapter {
        return $this->disk as nonnull;
    }

    public async function testValuesCanBeStoredAndRetrieved(): Awaitable<void> {
        $store = new StorageStore($this->disk(), 'cache', 'prefix:');

        self::assertTrue(await $store->put('foo', 'bar', 60));
        self::assertSame('bar', await $store->get('foo'));
        self::assertStringStartsWith('cache/', $store->path('foo'));
    }

    public async function testExpiredItemsReturnNullAndGetDeleted(
    ): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $store = new StorageStore($this->disk(), 'cache', '', $clock);

        await $store->put('foo', 'bar', 1);

        $clock->setTestNow(new \DateTimeImmutable('@1700000002'));

        self::assertNull(await $store->get('foo'));
        self::assertFalse(await $this->disk()->exists($store->path('foo')));
    }

    public async function testAddDoesNotOverwriteExistingValues(
    ): Awaitable<void> {
        $store = new StorageStore($this->disk(), 'cache');

        self::assertTrue(await $store->add('foo', 'bar', 60));
        self::assertFalse(await $store->add('foo', 'baz', 60));
        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testIncrementAndDecrementRetainExpiration(
    ): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $store = new StorageStore($this->disk(), 'cache', '', $clock);
        await $store->put('foo', 5, 60);

        self::assertSame(7, await $store->increment('foo', 2));
        self::assertSame(4, await $store->decrement('foo', 3));

        $clock->setTestNow(new \DateTimeImmutable('@1700000061'));

        self::assertNull(await $store->get('foo'));
    }

    public async function testTouchUpdatesExpiration(): Awaitable<void> {
        $clock = new Clock('UTC', 1700000000);
        $store = new StorageStore($this->disk(), 'cache', '', $clock);
        await $store->put('foo', 'bar', 2);

        $clock->setTestNow(new \DateTimeImmutable('@1700000001'));

        self::assertTrue(await $store->touch('foo', 60));

        $clock->setTestNow(new \DateTimeImmutable('@1700000002'));

        self::assertSame('bar', await $store->get('foo'));
    }

    public async function testForgetRemovesFlexibleCreatedKeyOnlyWhenParentIsForgotten(
    ): Awaitable<void> {
        $store = new StorageStore($this->disk(), 'cache');
        $created = Repository::FLEXIBLE_CREATED_KEY_PREFIX.'foo';

        await $store->put($created, true, 60);

        self::assertFalse(await $store->forget('foo'));
        self::assertTrue(await $this->disk()->exists($store->path($created)));

        await $store->put('foo', 'bar', 60);

        self::assertTrue(await $store->forget('foo'));
        self::assertFalse(await $this->disk()->exists($store->path('foo')));
        self::assertFalse(await $this->disk()->exists($store->path($created)));
    }

    public async function testFlushRemovesScopedDirectory(): Awaitable<void> {
        $store = new StorageStore($this->disk(), 'cache');

        await $store->put('foo', 'bar', 60);
        await $this->disk()->write('other/file', 'value');

        self::assertTrue(await $store->flush());
        self::assertNull(await $store->get('foo'));
        self::assertTrue(await $this->disk()->exists('other/file'));
    }
}

<<__EntryPoint>>
async function laravel_cache_storage_store_test(): Awaitable<void> {
    await (new CacheStorageStoreTest())->run();
}
