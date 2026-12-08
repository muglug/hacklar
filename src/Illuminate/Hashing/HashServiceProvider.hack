namespace Illuminate\Hashing;

use type Illuminate\Contracts\Hashing\Hasher;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

// Laravel's Illuminate\Hashing\HashServiceProvider. Laravel's "hash"
// binding is the HashManager class, and "hash.driver" is the Hasher
// contract, resolving to the default driver.
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class HashServiceProvider extends ServiceProvider implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<HashManager>(
                $container ==> new HashManager($container),
            );
            $services->singleton<Hasher>(
                $container ==> $container->get<HashManager>()->driver(),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[HashManager::class, Hasher::class];
    }
}
