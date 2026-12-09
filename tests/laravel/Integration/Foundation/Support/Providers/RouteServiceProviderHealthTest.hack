namespace Hacklar\Test\Laravel\Integration\Foundation\Support\Providers;

use type Hacklar\HttpLifecycleEvents;
use type Illuminate\Foundation\Application;
use type Illuminate\Routing\UrlGenerator;

/**
 * Port of laravel/framework tests/Integration/Foundation/Support/Providers/RouteServiceProviderHealthTest.php.
 *
 * Hack differences: withRouting() takes typed route loaders and a
 * configuration shape, so the application registers the health route
 * with shape('health' => '/up') and no web fixture file. DiagnosingHealth
 * listeners go on the HttpLifecycleEvents diagnostics dispatcher in place
 * of Event::listen().
 * Left out: test_health_route_can_be_cached_without_absolute_paths (routes
 * are typed closures with no serialized action to inspect).
 */
final class RouteServiceProviderHealthTest
    extends \Illuminate\Foundation\Testing\TestCase {
    <<__Override>>
    public async function createApplication(): Awaitable<Application> {
        $app = Application::configure((string)\sys_get_temp_dir())
            ->withRouting(null, shape('health' => '/up'))
            ->create();
        $app->instance<UrlGenerator>(
            new UrlGenerator('http://localhost', \HH\Lib\Str\repeat('k', 32)),
        );
        return $app;
    }

    public async function test_it_can_load_health_page(): Awaitable<void> {
        (await $this->get('/up'))
            ->assertOk()
            ->assertSee('Application up');
    }

    public async function test_it_returns_json_when_request_expects_json(
    ): Awaitable<void> {
        (await $this->getJson('/up'))
            ->assertOk()
            ->assertExactJson(dict['status' => 'up']);
    }

    public async function test_it_returns_json_failure_status_when_diagnosis_reports_a_problem(
    ): Awaitable<void> {
        $this->failDiagnosis();

        (await $this->getJson('/up'))
            ->assertStatus(500)
            ->assertExactJson(dict['status' => 'down']);
    }

    public async function test_it_renders_html_failure_page_when_diagnosis_reports_a_problem(
    ): Awaitable<void> {
        $this->failDiagnosis();

        (await $this->get('/up'))
            ->assertStatus(500)
            ->assertSee('experiencing problems');
    }

    private function failDiagnosis(): void {
        $this->app()
            ->get<HttpLifecycleEvents>()
            ->diagnostics
            ->listen(async $_event ==> {
                throw new \RuntimeException('Database connection refused.');
            });
    }
}

<<__EntryPoint>>
async function laravel_integration_foundation_support_providers_route_service_provider_health_test(
): Awaitable<void> {
    await (new RouteServiceProviderHealthTest())->run();
}
