namespace Illuminate\View;

use type HackCompat\View\Engines\{CallbackEngine, XhpEngine};
use type HackCompat\View\ViewRegistry;
use type Illuminate\Contracts\View\Factory as FactoryContract;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Support\ServiceProvider;
use type Illuminate\View\Engines\{EngineResolver, FileEngine};

/**
 * Laravel's ViewServiceProvider. Laravel's "view", "view.finder" and
 * "view.engine.resolver" bindings are the Factory class (and its
 * contract), ViewFinderInterface and EngineResolver. The finder is the
 * HackCompat\View\ViewRegistry singleton, where applications register
 * their callback and XHP views, over a FileViewFinder for the
 * application's view path (there is no view config, so paths come from
 * Application::viewPath()). The engines are file, callback and xhp; there
 * is no Blade compiler or PHP engine to register, so
 * registerBladeCompiler(), registerPhpEngine() and registerBladeEngine()
 * are replaced by registerCallbackEngine() and registerXhpEngine().
 */
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class ViewServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->registerFactory();
        $this->registerViewFinder();
        $this->registerEngineResolver();

        $this->app->terminating(async () ==> {
            Component::flushCache();
        });
    }

    // Register the view environment.
    public function registerFactory(): void {
        $this->app->withServices($services ==> {
            $services->singleton<Factory>($container ==> {
                // Next we need to grab the engine resolver instance that will be used by the
                // environment. The resolver will be used by an environment to get each of
                // the various engine implementations such as plain PHP or Blade engine.
                $resolver = $container->get<EngineResolver>();

                $finder = $container->get<ViewFinderInterface>();

                $factory = $this->createFactory($resolver, $finder);

                // We will also set the container instance on this view environment since the
                // view composers may be classes registered in the container, which allows
                // for great testable, flexible composers for the application developer.
                $factory->setContainer($container);

                $factory->share('app', $this->app);

                $this->app->terminating(async () ==> {
                    Component::forgetFactory();
                });

                return $factory;
            });

            $services->bind<FactoryContract>(
                $container ==> $container->get<Factory>(),
            );
        });
    }

    // Create a new Factory Instance.
    protected function createFactory(
        EngineResolver $resolver,
        ViewFinderInterface $finder,
    ): Factory {
        return new Factory($resolver, $finder);
    }

    // Register the view finder implementation.
    public function registerViewFinder(): void {
        $this->app->withServices($services ==> {
            $services->singleton<ViewRegistry>(
                $_container ==> new ViewRegistry(
                    new FileViewFinder(
                        new Filesystem(),
                        vec[$this->app->viewPath()],
                    ),
                ),
            );

            $services->bind<ViewFinderInterface>(
                $container ==> $container->get<ViewRegistry>(),
            );
        });
    }

    // Register the engine resolver instance.
    public function registerEngineResolver(): void {
        $this->app->withServices($services ==> {
            $services->singleton<EngineResolver>($container ==> {
                $resolver = new EngineResolver();

                // Next, we will register the various view engines with the resolver so that the
                // environment will resolve the engines needed for various views based on the
                // extension of view file. We call a method for each of the view's engines.
                $this->registerFileEngine($resolver);
                $this->registerCallbackEngine($resolver, $container);
                $this->registerXhpEngine($resolver, $container);

                return $resolver;
            });
        });
    }

    // Register the file engine implementation.
    public function registerFileEngine(EngineResolver $resolver): void {
        $resolver->register('file', () ==> new FileEngine(new Filesystem()));
    }

    // Register the engine for views registered as callbacks.
    private function registerCallbackEngine(
        EngineResolver $resolver,
        \Illuminate\Container\Container $container,
    ): void {
        $resolver->register(
            ViewRegistry::CALLBACK_EXTENSION,
            () ==> new CallbackEngine($container->get<ViewRegistry>()),
        );
    }

    // Register the engine for views registered as XHP.
    private function registerXhpEngine(
        EngineResolver $resolver,
        \Illuminate\Container\Container $container,
    ): void {
        $resolver->register(
            ViewRegistry::XHP_EXTENSION,
            () ==> new XhpEngine($container->get<ViewRegistry>()),
        );
    }
}
