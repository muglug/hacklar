namespace Illuminate\Image;

use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

// Laravel's Illuminate\Image\ImageServiceProvider. Laravel's "image"
// binding is the ImageManager class.
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
final class ImageServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->scoped<ImageManager>(
                $container ==> new ImageManager($container),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[ImageManager::class];
    }
}
