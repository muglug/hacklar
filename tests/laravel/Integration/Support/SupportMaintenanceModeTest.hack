namespace Hacklar\Test\Laravel\Integration\Support;

use type Hacklar\Test\Laravel\Foundation\Testing\ApplicationTestCase;
use type Illuminate\Contracts\Config\Repository as ConfigRepository;
use type Illuminate\Contracts\Foundation\{
    MaintenanceMode as MaintenanceModeContract,
    MaintenanceModePayload,
};
use type Illuminate\Foundation\MaintenanceModeManager;
use type Illuminate\Foundation\Providers\FoundationServiceProvider;

final class TestMaintenanceMode implements MaintenanceModeContract {
    public async function activate(
        MaintenanceModePayload $_payload,
    ): Awaitable<void> {}

    public async function deactivate(): Awaitable<void> {}

    public async function active(): Awaitable<bool> {
        return false;
    }

    public async function data(): Awaitable<?MaintenanceModePayload> {
        return null;
    }
}

/**
 * Port of laravel/framework tests/Integration/Support/SupportMaintenanceModeTest.php.
 *
 * MaintenanceMode::extend() is extend() on the manager the
 * FoundationServiceProvider registers, and app.maintenance.driver is set
 * on a config repository bound before the manager is built.
 */
final class SupportMaintenanceModeTest extends ApplicationTestCase {
    public function testExtends(): void {
        $this->app()->instance<ConfigRepository>(
            new \Illuminate\Config\Repository(
                dict['app' => dict['maintenance' => dict['driver' => 'test']]],
            ),
        );
        (new FoundationServiceProvider($this->app()))
            ->registerMaintenanceModeManager();

        $this->app()
            ->get<MaintenanceModeManager>()
            ->extend('test', $_ ==> new TestMaintenanceMode());

        self::assertInstanceOf(
            TestMaintenanceMode::class,
            $this->app()->maintenanceMode(),
        );
    }
}

<<__EntryPoint>>
async function laravel_integration_support_support_maintenance_mode_test(
): Awaitable<void> {
    await (new SupportMaintenanceModeTest())->run();
}
