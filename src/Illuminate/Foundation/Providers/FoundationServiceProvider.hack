namespace Illuminate\Foundation\Providers;

use type Illuminate\Contracts\Foundation\MaintenanceMode;
use type Illuminate\Foundation\MaintenanceModeManager;
use type Illuminate\Foundation\Console\Kernel as ConsoleKernel;

/**
 * Laravel's FoundationServiceProvider. What remains to register here is
 * the maintenance mode manager, with MaintenanceMode bound to its default
 * driver (file unless app.maintenance.driver says otherwise; the
 * application binds an array driver until this provider runs), the
 * console Schedule, resolved from the console kernel, and Uri's URL
 * generator resolver (which the Application constructor also sets, so
 * applications without this provider have it). The rest of Laravel's
 * provider has no counterpart or lives elsewhere:
 * - Request validation and signature macros are Request methods.
 * - The dumper, exception renderer and error views need Symfony's
 *   VarDumper and Blade; errors render through the Handler's XHP pages.
 * - Deferred callbacks belong to each request or console run, which
 *   runs them itself, so no CommandFinished or JobAttempted listener is
 *   needed.
 * - The HTTP client factory is built by the application with its own
 *   configuration.
 * Vite is bound as a singleton over the public build directory, as
 * Laravel's provider does; an application may bind its own.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class FoundationServiceProvider
    extends \Illuminate\Support\AggregateServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        parent::register();
        $this->registerConsoleSchedule();
        $this->registerUriUrlGeneration();
        $this->registerMaintenanceModeManager();
        $this->registerVite();
    }

    // Register Vite over the public build directory, as Laravel's
    // singletons list does.
    private function registerVite(): void {
        $this->app->withServices($services ==> {
            $services->singleton<\Illuminate\Foundation\Vite>(
                $_container ==> new \Illuminate\Foundation\Vite(
                    $this->app->publicPath('build'),
                ),
            );
        });
    }

    // Register the console schedule implementation.
    public function registerConsoleSchedule(): void {
        $this->app->withServices($services ==> {
            $services->singleton<\Illuminate\Console\Scheduling\Schedule>(
                $container ==> $container->get<ConsoleKernel>()
                    ->resolveConsoleSchedule(),
            );
        });
    }

    // Register the URL resolver for the URI class.
    protected function registerUriUrlGeneration(): void {
        \Illuminate\Support\Uri::setUrlGeneratorResolver(
            () ==> tuple(
                $this->app->get<\Illuminate\Routing\UrlGenerator>(),
                $this->app->router(),
            ),
        );
    }

    // Register the maintenance mode manager service.
    public function registerMaintenanceModeManager(): void {
        $this->app->withServices($services ==> {
            $services->singleton<MaintenanceModeManager>(
                $container ==> new MaintenanceModeManager($container),
            );
            $services->singleton<MaintenanceMode>(
                $container ==> $container->get<MaintenanceModeManager>()
                    ->driver(),
            );
        });
    }
}
