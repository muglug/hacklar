namespace Hacklar\Test\Laravel\Integration\Foundation;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\ServiceProvider;

/**
 * Port of laravel/framework
 * tests/Integration/Foundation/FoundationServiceProvidersTest.php.
 *
 * Laravel's providers set container keys; the Hack providers record what
 * ran on a typed flags object bound in the container. The package provider
 * is given to withProviders() and the application is booted.
 */
final class FoundationServiceProvidersTest extends TestCase {
    public function testItCanBootServiceProviderRegisteredFromAnotherServiceProvider(
    ): void {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->withProviders(vec[HeadServiceProvider::class])
            ->create();
        $flags = new TailServiceProviderFlags();
        $app->instance<TailServiceProviderFlags>($flags);

        $app->boot();

        self::assertTrue($flags->registered);
        self::assertTrue($flags->booted);
    }
}

final class TailServiceProviderFlags {
    public bool $registered = false;
    public bool $booted = false;
}

final class HeadServiceProvider extends ServiceProvider {
    <<__Override>>
    public function boot(): void {
        $this->app->register(TailServiceProvider::class);
    }
}

final class TailServiceProvider extends ServiceProvider {
    <<__Override>>
    public function register(): void {
        $this->app->get<TailServiceProviderFlags>()->registered = true;
    }

    <<__Override>>
    public function boot(): void {
        $this->app->get<TailServiceProviderFlags>()->booted = true;
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_service_providers_test(
): Awaitable<void> {
    await (new FoundationServiceProvidersTest())->run();
}
