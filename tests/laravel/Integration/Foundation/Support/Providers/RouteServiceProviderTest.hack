namespace Hacklar\Test\Laravel\Integration\Foundation\Support\Providers;

use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Support\Providers\RouteServiceProvider;
use type Illuminate\Http\Response;
use type Illuminate\Routing\UrlGenerator;

/**
 * Port of laravel/framework
 * tests/Integration/Foundation/Support/Providers/RouteServiceProviderTest.php.
 *
 * The application is built with configure(), withProviders() and
 * withRouting() as in Laravel; the route closures take the router. The
 * empty withMiddleware() and withExceptions() callbacks are left off.
 * withRouting() loads its routes through the application rather than by
 * registering the framework's RouteServiceProvider, so the first case
 * checks only the application's provider.
 */
final class RouteServiceProviderTest
    extends \Illuminate\Foundation\Testing\TestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->withProviders(vec[AppRouteServiceProvider::class])
            ->withRouting(($router, $_container) ==> {
                $router->get('login', async $_ ==> new Response('Login'))
                    ->name('login');
            })
            ->create();
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        return $app;
    }

    public function test_it_can_register_multiple_route_service_providers(
    ): void {
        // Testbench registers the configured providers before each case;
        // here the first request does, so the case registers them.
        $this->app->registerConfiguredProviders();
        $loaded = $this->app->getLoadedProviders();
        self::assertTrue($loaded[nameof AppRouteServiceProvider] ?? false);
    }

    public async function test_it_can_uses_routes_registered_using_bootstrap_file(
    ): Awaitable<void> {
        (await $this->get('/login'))->assertOk()->assertSee('Login');
    }

    public async function test_it_can_uses_routes_registered_using_configuration_file(
    ): Awaitable<void> {
        (await $this->get('/dashboard'))->assertOk()->assertSee('Hello');
    }
}

final class AppRouteServiceProvider extends RouteServiceProvider {
    <<__Override>>
    public function boot(): void {
        $this->routes($router ==> {
            $router->get('dashboard', async $_ ==> new Response('Hello'))
                ->name('dashboard');
        });
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_support_providers_route_service_provider_test(
): Awaitable<void> {
    await (new RouteServiceProviderTest())->run();
}
