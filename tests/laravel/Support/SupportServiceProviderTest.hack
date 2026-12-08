namespace Hacklar\Test\Laravel\Support;

use namespace HH\Lib\C;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Config\Repository as Config;
use type Illuminate\Filesystem\Filesystem;
use type Illuminate\Foundation\Application;
use type Illuminate\Support\ServiceProvider;
use type Illuminate\Translation\{FileLoader, Translator};

/**
 * Port of laravel/framework tests/Support/SupportServiceProviderTest.php.
 *
 * The translator is a real Translator over a FileLoader, whose paths and
 * namespaces the assertions read, in place of a Double expecting addPath
 * and addNamespace. publishes() and publishesMigrations() take a vec of
 * groups rather than a string or an array.
 *
 * Added for this port: loadViewsFrom, loadJsonTranslationsFrom, loadRoutesFrom,
 * mergeConfigFrom, replaceConfigRecursivelyFrom, commands and
 * defaultProviders.
 *
 * Left out: testPublishesMigrations' update_date_on_publish cases (the
 * publish command does not rename migrations here, so the config switch
 * has no meaning) and test_can_remove_provider (providers are listed in
 * code; there is no bootstrap/providers.php file to rewrite).
 */
final class SupportServiceProviderTest extends TestCase {
    private ?Application $app = null;

    <<__Override>>
    protected function setUp(): void {
        ServiceProvider::$publishes = dict[];
        ServiceProvider::$publishGroups = dict[];

        $app = new Application('/base');
        $app->instance<Config>(new Config());
        $this->app = $app;

        (new ServiceProviderForTestingOne($app))->boot();
        (new ServiceProviderForTestingTwo($app))->boot();
    }

    private function app(): Application {
        $app = $this->app;
        invariant($app is nonnull, 'setUp ran');
        return $app;
    }

    public function testPublishableServiceProviders(): void {
        self::assertSame(
            vec[
                nameof ServiceProviderForTestingOne,
                nameof ServiceProviderForTestingTwo,
            ],
            ServiceProvider::publishableProviders(),
        );
    }

    public function testPublishableGroups(): void {
        self::assertSame(
            vec[
                'some_tag',
                'tag_one',
                'tag_two',
                'tag_three',
                'tag_four',
                'tag_five',
            ],
            ServiceProvider::publishableGroups(),
        );
    }

    public function testSimpleAssetsArePublishedCorrectly(): void {
        self::assertSame(
            dict[
                'source/unmarked/one' => 'destination/unmarked/one',
                'source/tagged/one' => 'destination/tagged/one',
                'source/tagged/multiple' => 'destination/tagged/multiple',
                'source/unmarked/two' => 'destination/unmarked/two',
                'source/tagged/three' => 'destination/tagged/three',
                'source/tagged/multiple_two' =>
                    'destination/tagged/multiple_two',
            ],
            ServiceProvider::pathsToPublish(
                nameof ServiceProviderForTestingOne,
            ),
        );
    }

    public function testMultipleAssetsArePublishedCorrectly(): void {
        self::assertSame(
            dict[
                'source/unmarked/two/a' => 'destination/unmarked/two/a',
                'source/unmarked/two/b' => 'destination/unmarked/two/b',
                'source/unmarked/two/c' => 'destination/tagged/two/a',
                'source/tagged/two/a' => 'destination/tagged/two/a',
                'source/tagged/two/b' => 'destination/tagged/two/b',
            ],
            ServiceProvider::pathsToPublish(
                nameof ServiceProviderForTestingTwo,
            ),
        );
    }

    public function testSimpleTaggedAssetsArePublishedCorrectly(): void {
        self::assertSame(
            dict['source/tagged/one' => 'destination/tagged/one'],
            ServiceProvider::pathsToPublish(
                nameof ServiceProviderForTestingOne,
                'some_tag',
            ),
        );
    }

    public function testMultipleTaggedAssetsArePublishedCorrectly(): void {
        self::assertSame(
            dict[
                'source/tagged/two/a' => 'destination/tagged/two/a',
                'source/tagged/two/b' => 'destination/tagged/two/b',
            ],
            ServiceProvider::pathsToPublish(
                nameof ServiceProviderForTestingTwo,
                'some_tag',
            ),
        );
    }

    public function testMultipleTaggedAssetsAreMergedCorrectly(): void {
        self::assertSame(
            dict[
                'source/tagged/one' => 'destination/tagged/one',
                'source/tagged/two/a' => 'destination/tagged/two/a',
                'source/tagged/two/b' => 'destination/tagged/two/b',
            ],
            ServiceProvider::pathsToPublish(null, 'some_tag'),
        );
    }

    public function testPublishesMigrations(): void {
        $provider = new ServiceProviderForTestingOne($this->app());
        $provider->publishMigration(
            dict['source/tagged/four' => 'destination/tagged/four'],
            vec['tag_four'],
        );
        self::assertTrue(C\contains(
            ServiceProvider::publishableMigrationPaths(),
            'source/tagged/four',
        ));
    }

    public function testLoadTranslationsFromWithoutNamespace(): void {
        $loader = $this->translatorLoader();
        $provider = new ServiceProviderForTestingOne($this->app());
        $provider->translationsFrom(__DIR__.'/translations');
        self::assertTrue(C\contains($loader->paths(), __DIR__.'/translations'));
    }

    public function testLoadTranslationsFromWithNamespace(): void {
        $loader = $this->translatorLoader();
        $provider = new ServiceProviderForTestingOne($this->app());
        $provider->translationsFrom(__DIR__.'/translations', 'namespace');
        self::assertSame(
            __DIR__.'/translations',
            $loader->namespaces()['namespace'] ?? null,
        );
    }

    public function testLoadTranslationsWaitForTheTranslator(): void {
        $app = $this->app();
        $loader = new FileLoader(new Filesystem(), vec[]);
        $app->singleton<Translator>($_ ==> new Translator($loader, 'en'));
        $provider = new ServiceProviderForTestingOne($app);
        $provider->translationsFrom(__DIR__.'/translations');
        $provider->jsonTranslationsFrom(__DIR__.'/json');
        self::assertSame(vec[], $loader->paths());
        $app->make<Translator>();
        self::assertSame(vec[__DIR__.'/translations'], $loader->paths());
        self::assertSame(vec[__DIR__.'/json'], $loader->jsonPaths());
    }

    public function testLoadViewsFromWaitsForTheViewFactory(): void {
        $app = $this->app();
        $finder = new \Illuminate\View\FileViewFinder(new Filesystem(), vec[]);
        $app->singleton<\Illuminate\View\Factory>(
            $_ ==> new \Illuminate\View\Factory(
                new \Illuminate\View\Engines\EngineResolver(),
                $finder,
            ),
        );
        $provider = new ServiceProviderForTestingOne($app);
        $provider->viewsFrom(__DIR__.'/views', 'package');
        self::assertSame(dict[], $finder->getHints());
        $app->make<\Illuminate\View\Factory>();
        self::assertSame(
            dict['package' => vec[__DIR__.'/views']],
            $finder->getHints(),
        );
    }

    public function testLoadRoutesFrom(): void {
        $app = $this->app();
        $provider = new ServiceProviderForTestingOne($app);
        $provider->routesFrom(($router, $_) ==> {
            $router->get(
                '/provider',
                async $_ ==> \Illuminate\Http\Response::json('ok'),
            );
        });
        $app->boot();
        self::assertTrue(
            C\any($app->routes(), $route ==> $route->uri() === '/provider'),
        );
    }

    public function testMergeConfigFrom(): void {
        $app = $this->app();
        $config = $app->make<Config>();
        $config->set('package', dict[
            'name' => 'app',
            'nested' => dict[
                'a' => 1,
            ],
        ]);
        $provider = new ServiceProviderForTestingOne($app);
        $provider->mergeConfig(
            dict[
                'name' => 'package',
                'debug' => false,
                'nested' => dict[
                    'b' => 2,
                ],
            ],
            'package',
        );
        self::assertSame('app', $config->get('package.name'));
        self::assertFalse($config->get('package.debug'));
        self::assertSame(dict['a' => 1], $config->get('package.nested'));
    }

    public function testReplaceConfigRecursivelyFrom(): void {
        $app = $this->app();
        $config = $app->make<Config>();
        $config->set('package', dict[
            'name' => 'app',
            'nested' => dict[
                'a' => 1,
            ],
        ]);
        $provider = new ServiceProviderForTestingOne($app);
        $provider->replaceConfig(
            dict['name' => 'package', 'nested' => dict['a' => 0, 'b' => 2]],
            'package',
        );
        self::assertSame('app', $config->get('package.name'));
        self::assertSame(
            dict['a' => 1, 'b' => 2],
            $config->get('package.nested'),
        );
    }

    public function testCommandsAreResolvedWhenArtisanStarts(): void {
        \Illuminate\Console\Application::forgetBootstrappers();
        $provider = new ServiceProviderForTestingOne($this->app());
        $provider->commands(vec[new ServiceProviderTestCommand()]);
        $artisan = new \Illuminate\Console\Application();
        self::assertTrue($artisan->has('provider:test'));
        \Illuminate\Console\Application::forgetBootstrappers();
    }

    public function testDefaultProviders(): void {
        self::assertTrue(C\contains(
            ServiceProvider::defaultProviders()->toArray(),
            \Illuminate\Cache\CacheServiceProvider::class,
        ));
    }

    private function translatorLoader(): FileLoader {
        $loader = new FileLoader(new Filesystem(), vec[]);
        $this->app()->instance<Translator>(new Translator($loader, 'en'));
        return $loader;
    }
}

final class ServiceProviderTestCommand extends \Illuminate\Console\Command {
    public function __construct() {
        $this->signature = 'provider:test';
    }

    <<__Override>>
    public function register(\Illuminate\Console\Application $artisan): void {
        $this->registerSignature($artisan, async $_ ==> {});
    }
}

final class ServiceProviderForTestingOne extends ServiceProvider {
    <<__Override>>
    public function boot(): void {
        $this->publishes(
            dict['source/unmarked/one' => 'destination/unmarked/one'],
        );
        $this->publishes(
            dict['source/tagged/one' => 'destination/tagged/one'],
            vec['some_tag'],
        );
        $this->publishes(
            dict['source/tagged/multiple' => 'destination/tagged/multiple'],
            vec['tag_one', 'tag_two'],
        );

        $this->publishesMigrations(
            dict['source/unmarked/two' => 'destination/unmarked/two'],
        );
        $this->publishesMigrations(
            dict['source/tagged/three' => 'destination/tagged/three'],
            vec['tag_three'],
        );
        $this->publishesMigrations(
            dict[
                'source/tagged/multiple_two' =>
                    'destination/tagged/multiple_two',
            ],
            vec['tag_four', 'tag_five'],
        );
    }

    // Laravel's test calls the protected loaders through Closure::call.
    public function publishMigration(
        dict<string, string> $paths,
        vec<string> $groups,
    ): void {
        $this->publishesMigrations($paths, $groups);
    }

    public function translationsFrom(
        string $path,
        ?string $namespace = null,
    ): void {
        $this->loadTranslationsFrom($path, $namespace);
    }

    public function viewsFrom(string $path, string $namespace): void {
        $this->loadViewsFrom($path, $namespace);
    }

    public function jsonTranslationsFrom(string $path): void {
        $this->loadJsonTranslationsFrom($path);
    }

    public function routesFrom(
        \Illuminate\Routing\RouteFileLoader $routes,
    ): void {
        $this->loadRoutesFrom($routes);
    }

    public function mergeConfig(
        dict<arraykey, mixed> $items,
        string $key,
    ): void {
        $this->mergeConfigFrom($items, $key);
    }

    public function replaceConfig(
        dict<arraykey, mixed> $items,
        string $key,
    ): void {
        $this->replaceConfigRecursivelyFrom($items, $key);
    }
}

final class ServiceProviderForTestingTwo extends ServiceProvider {
    <<__Override>>
    public function boot(): void {
        $this->publishes(
            dict['source/unmarked/two/a' => 'destination/unmarked/two/a'],
        );
        $this->publishes(
            dict['source/unmarked/two/b' => 'destination/unmarked/two/b'],
        );
        $this->publishes(
            dict['source/unmarked/two/c' => 'destination/tagged/two/a'],
        );
        $this->publishes(
            dict['source/tagged/two/a' => 'destination/tagged/two/a'],
            vec['some_tag'],
        );
        $this->publishes(
            dict['source/tagged/two/b' => 'destination/tagged/two/b'],
            vec['some_tag'],
        );
    }
}

<<__EntryPoint>>
async function laravel_support_service_provider_test(): Awaitable<void> {
    await (new SupportServiceProviderTest())->run();
}
