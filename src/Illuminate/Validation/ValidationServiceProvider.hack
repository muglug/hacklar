namespace Illuminate\Validation;

use type Illuminate\Contracts\Support\DeferrableProvider;
use type Illuminate\Contracts\Translation\Translator;
use type Illuminate\Contracts\Validation\UncompromisedVerifier;
use type Illuminate\Support\ServiceProvider;

/**
 * Laravel's Illuminate\Validation\ValidationServiceProvider. Laravel's
 * "validator" binding is the Factory class (and its contract) and
 * "validation.presence" is the PresenceVerifierInterface over the bound
 * DatabaseManager. The uncompromised verifier needs the HTTP client
 * factory, so it is bound when that factory is.
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class ValidationServiceProvider
    extends ServiceProvider
    implements DeferrableProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerPresenceVerifier();
        $this->registerUncompromisedVerifier();
        $this->registerValidationFactory();
    }

    // Register the validation factory.
    protected function registerValidationFactory(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Factory>($container ==> {
                $validator =
                    new Factory($container->get<Translator>(), $container);

                // The validation presence verifier is responsible for
                // determining the existence of values in a given data
                // collection, typically a relational database.
                if ($container->bound<\Illuminate\Database\DatabaseManager>())
                    $validator->setPresenceVerifier(
                        $container->get<PresenceVerifierInterface>(),
                    );

                return $validator;
            });
            $services->bind<\Illuminate\Contracts\Validation\Factory>(
                $container ==> $container->get<Factory>(),
            );
        });
    }

    // Register the database presence verifier.
    protected function registerPresenceVerifier(): void {
        $this->app->withServices($services ==> {
            $services->singleton<PresenceVerifierInterface>(
                $container ==> new DatabasePresenceVerifier(
                    $container->get<\Illuminate\Database\DatabaseManager>(),
                ),
            );
        });
    }

    // Register the uncompromised password verifier.
    protected function registerUncompromisedVerifier(): void {
        $this->app->withServices($services ==> {
            $services->singleton<UncompromisedVerifier>(
                $container ==> new NotPwnedVerifier(
                    $container->get<\Illuminate\Http\Client\Factory>(),
                ),
            );
        });
    }

    // Get the services provided by the provider.
    <<__Override>>
    public function provides(): vec<class<nonnull>> {
        return vec[
            Factory::class,
            \Illuminate\Contracts\Validation\Factory::class,
            PresenceVerifierInterface::class,
            UncompromisedVerifier::class,
        ];
    }
}
