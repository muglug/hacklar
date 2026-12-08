namespace Illuminate\Pipeline;

use type Illuminate\Contracts\Pipeline\Hub as PipelineHubContract;
use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Support\ServiceProvider;

// Laravel's Illuminate\Pipeline\PipelineServiceProvider. The Hub contract
// is a shared Hub; Laravel's "pipeline" binding is a fresh
// Pipeline<mixed, mixed> per resolution, also bound as
// HackCompat\Support\Facades\PipelineBinding for the Pipeline facade,
// since the container cannot resolve Pipeline<mixed, mixed> by its full
// type.
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class PipelineServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<PipelineHubContract>(
                $container ==> new Hub($container),
            );
            $services->bind<Pipeline<mixed, mixed>>(
                $container ==> new Pipeline<mixed, mixed>($container),
            );
            $services->bind<\HackCompat\Support\Facades\PipelineBinding>(
                $container ==> new \HackCompat\Support\Facades\PipelineBinding(
                    new Pipeline<mixed, mixed>($container),
                ),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[
            PipelineHubContract::class,
            Pipeline::class,
            \HackCompat\Support\Facades\PipelineBinding::class,
        ];
    }
}
