namespace Illuminate\Foundation\Bootstrap;

use type Illuminate\Foundation\Application;
use type Illuminate\Support\Facades\Facade;

/**
 * Laravel's RegisterFacades: forgets the facades' resolved services and
 * points them at the application's container. Laravel also registers
 * the configured class aliases with AliasLoader; Hack cannot alias
 * classes at autoload time, so facades are used by their full names.
 * The HTTP kernel bootstraps on the first request rather than when the
 * application is made, so when the facades already point at this
 * application (as the testing setup leaves them, perhaps with fakes) their
 * resolved services are kept.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's bootstrapper is extensible. */
class RegisterFacades extends \Hacklar\Bootstrapper {
    // Bootstrap the given application.
    <<__Override>>
    public function bootstrap(Application $app): void {
        if (Facade::getFacadeApplication() === $app) return;
        Facade::clearResolvedInstances();

        Facade::setFacadeApplication($app);
    }
}
