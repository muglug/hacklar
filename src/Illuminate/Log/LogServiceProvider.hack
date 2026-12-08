namespace Illuminate\Log;

use type Illuminate\Support\ServiceProvider;

// Laravel's Illuminate\Log\LogServiceProvider. Laravel's "log" binding is
// the LogManager class.
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class LogServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<LogManager>(
                $container ==> new LogManager($container),
            );
        });
    }
}
