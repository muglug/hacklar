namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, Repository};
use type Illuminate\Foundation\CacheBasedMaintenanceMode;

/**
 * Port of laravel/framework tests/Foundation/FoundationCacheBasedMaintenanceModeTest.php.
 *
 * Hack differences:
 * - The mode takes the cache repository itself, where Laravel takes the
 *   cache factory and a store name and calls store() on each use, so the
 *   tests use an array-store repository and check its contents in place
 *   of Laravel's test doubles and their expected store() calls.
 * - The payload is the typed maintenance options shape rather than a
 *   list, so ['payload'] is shape('secret' => 'payload').
 * - The methods are asynchronous, and active() checks for a non-null
 *   value where Laravel calls has(), which is the same for this store.
 */
final class FoundationCacheBasedMaintenanceModeTest extends TestCase {
    private static function cache(): Repository {
        return new Repository(new ArrayStore());
    }

    public async function test_it_determines_whether_maintenance_mode_is_active(
    ): Awaitable<void> {
        $cache = self::cache();
        $manager = new CacheBasedMaintenanceMode($cache, 'key');

        self::assertFalse(await $manager->active());

        await $cache->put('key', shape('secret' => 'payload'));
        self::assertTrue(await $manager->active());
    }

    public async function test_it_retrieves_payload_from_cache(
    ): Awaitable<void> {
        $cache = self::cache();
        $manager = new CacheBasedMaintenanceMode($cache, 'key');

        await $cache->put('key', shape('secret' => 'payload'));
        self::assertSame(shape('secret' => 'payload'), await $manager->data());
    }

    public async function test_it_stores_payload_in_cache(): Awaitable<void> {
        $cache = self::cache();
        $manager = new CacheBasedMaintenanceMode($cache, 'key');

        await $manager->activate(shape('secret' => 'payload'));

        self::assertSame(
            shape('secret' => 'payload'),
            await $cache->get('key'),
        );
    }

    public async function test_it_removes_payload_from_cache(
    ): Awaitable<void> {
        $cache = self::cache();
        $manager = new CacheBasedMaintenanceMode($cache, 'key');
        await $cache->put('key', shape('secret' => 'payload'));

        await $manager->deactivate();

        self::assertFalse(await $cache->has('key'));
    }
}

<<__EntryPoint>>
async function laravel_foundation_cache_based_maintenance_mode_test(
): Awaitable<void> {
    await (new FoundationCacheBasedMaintenanceModeTest())->run();
}
