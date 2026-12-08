namespace Illuminate\Foundation\Bootstrap;

use type Illuminate\Foundation\Application;
use type Illuminate\Support\Facades\Facade;

/**
 * Laravel's RegisterFacades: forgets the facades' resolved services and
 * points them at the application's container. Laravel also registers
 * the configured class aliases with AliasLoader; Hack cannot alias
 * classes at autoload time, so facades are used by their full names.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's bootstrapper is extensible. */
class RegisterFacades extends \Hacklar\Bootstrapper {
    // Bootstrap the given application.
    <<__Override>>
    public function bootstrap(Application $app): void {
        Facade::clearResolvedInstances();

        Facade::setFacadeApplication($app->container());
    }
}
