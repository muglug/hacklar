namespace Hacklar\Test\Laravel\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\ArrayMaintenanceMode;

/**
 * Port of laravel/framework tests/Foundation/FoundationArrayMaintenanceModeTest.php.
 *
 * The payload is the typed maintenance options shape rather than a list,
 * so ['payload'] is shape('secret' => 'payload'). The methods are
 * asynchronous, and data() returns null once maintenance mode is off,
 * where Laravel returns an empty array, so a single read tells whether
 * the application is down.
 */
final class FoundationArrayMaintenanceModeTest extends TestCase {
    public async function test_it_determines_whether_maintenance_mode_is_active(
    ): Awaitable<void> {
        $manager = new ArrayMaintenanceMode();

        self::assertFalse(await $manager->active());

        await $manager->activate(shape('secret' => 'payload'));
        self::assertTrue(await $manager->active());
    }

    public async function test_it_retrieves_payload(): Awaitable<void> {
        $manager = new ArrayMaintenanceMode();

        await $manager->activate(shape('secret' => 'payload'));
        self::assertSame(shape('secret' => 'payload'), await $manager->data());
    }

    public async function test_it_stores_payload(): Awaitable<void> {
        $manager = new ArrayMaintenanceMode();

        await $manager->activate(shape('secret' => 'payload'));

        self::assertTrue(await $manager->active());
        self::assertSame(shape('secret' => 'payload'), await $manager->data());
    }

    public async function test_it_removes_payload(): Awaitable<void> {
        $manager = new ArrayMaintenanceMode();

        await $manager->activate(shape('secret' => 'payload'));
        await $manager->deactivate();

        self::assertFalse(await $manager->active());
        self::assertNull(await $manager->data());
    }
}

<<__EntryPoint>>
async function laravel_foundation_array_maintenance_mode_test(
): Awaitable<void> {
    await (new FoundationArrayMaintenanceModeTest())->run();
}
