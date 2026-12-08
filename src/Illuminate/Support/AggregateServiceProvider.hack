namespace Illuminate\Support;

/**
 * Laravel's AggregateServiceProvider: registers a list of providers.
 * Subclasses list them in $providers, as in Laravel.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend it with their provider list. */
class AggregateServiceProvider extends ServiceProvider {
    protected vec<class<ServiceProvider>> $providers = vec[];

    // The registered provider instances.
    protected vec<ServiceProvider> $instances = vec[];

    <<__Override>>
    public function register(): void {
        $this->instances = vec[];
        foreach ($this->providers as $provider)
            $this->instances[] = $this->app->register($provider);
    }

    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        $provides = vec[];
        foreach ($this->providers as $provider) {
            foreach ($this->app->resolveProvider($provider)->provides() as $one)
                $provides[] = $one;
        }
        return $provides;
    }
}
