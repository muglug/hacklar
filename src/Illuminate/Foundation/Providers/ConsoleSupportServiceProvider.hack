namespace Illuminate\Foundation\Providers;

/**
 * Laravel's ConsoleSupportServiceProvider: registers the Artisan and
 * migration providers. Laravel's list also has ComposerServiceProvider,
 * which is not ported (the port is not installed through Composer).
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class ConsoleSupportServiceProvider
    extends \Illuminate\Support\AggregateServiceProvider
    implements \Illuminate\Contracts\Support\DeferrableProvider {
    // The provider class names.
    protected vec<class<\Illuminate\Support\ServiceProvider>> $providers = vec[
        ArtisanServiceProvider::class,
        \Illuminate\Database\MigrationServiceProvider::class,
    ];
}
