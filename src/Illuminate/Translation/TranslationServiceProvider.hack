namespace Illuminate\Translation;

use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Contracts\Translation\Loader;
use type Illuminate\Contracts\Translation\Translator as TranslatorContract;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Support\ServiceProvider;

// Laravel's Illuminate\Translation\TranslationServiceProvider. Laravel's
// 'translator' and 'translation.loader' bindings are the Translator class
// (and its contract) and the Loader contract.
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class TranslationServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerLoader();

        $this->app->withServices($services ==> {
            $services->singleton<Translator>($container ==> {
                $loader = $container->get<Loader>();

                // When registering the translator component, we'll need to set the default
                // locale as well as the fallback locale. So, we'll grab the application
                // configuration so we can easily get both of these values from there.
                $locale = $this->app->getLocale();

                $trans = new Translator($loader, $locale);

                $trans->setFallback($this->app->getFallbackLocale());

                return $trans;
            });

            $services->bind<TranslatorContract>(
                $container ==> $container->get<Translator>(),
            );
        });
    }

    // Register the translation line loader.
    protected function registerLoader(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Loader>(
                $_container ==> new FileLoader(
                    new Filesystem(),
                    vec[__DIR__.'/lang', $this->app->langPath()],
                ),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[Translator::class, TranslatorContract::class, Loader::class];
    }
}
