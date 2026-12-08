namespace Illuminate\Concurrency;

use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

// Laravel's ConcurrencyServiceProvider: binds the ConcurrencyManager.
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class ConcurrencyServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<ConcurrencyManager>(
                $container ==> new ConcurrencyManager($container),
            );
        });
    }

    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[ConcurrencyManager::class];
    }
}
