namespace Illuminate\Foundation\Providers;

use type Illuminate\Contracts\Foundation\MaintenanceMode;
use type Illuminate\Foundation\MaintenanceModeManager;

/**
 * Laravel's FoundationServiceProvider. What remains to register here is
 * the maintenance mode manager, with MaintenanceMode bound to its default
 * driver (file unless app.maintenance.driver says otherwise; the
 * application binds an array driver until this provider runs). The rest
 * of Laravel's provider has no counterpart or lives elsewhere:
 * - Uri's URL generator resolver is set by the Application constructor.
 * - Request validation and signature macros are Request methods.
 * - The dumper, exception renderer and error views need Symfony's
 *   VarDumper and Blade; errors render through the Handler's XHP pages.
 * - Deferred callbacks belong to each request or console run, which
 *   runs them itself, so no CommandFinished or JobAttempted listener is
 *   needed; the console Schedule is built by the console kernel.
 * - The HTTP client factory and Vite are built by the application with
 *   their own configuration (Vite takes its asset root).
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class FoundationServiceProvider
    extends \Illuminate\Support\AggregateServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        parent::register();
        $this->registerMaintenanceModeManager();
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
