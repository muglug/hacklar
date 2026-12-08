namespace Illuminate\Cookie;

use type Illuminate\Config\Repository;
use type Illuminate\Contracts\Cookie\{Factory, QueueingFactory};
use type Illuminate\Support\ServiceProvider;

// Laravel's Illuminate\Cookie\CookieServiceProvider. Laravel's "cookie"
// binding is the CookieJar class, with the Factory and QueueingFactory
// contracts resolving to it. The jar's default scope comes from the
// session.* config in the bound config Repository, when there is one.
/* HAKANA_IGNORE[UnusedClass] Applications list it in their providers. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel providers may customize their registration. */
class CookieServiceProvider extends ServiceProvider {
    // Register the service provider.
    <<__Override>>
    public function register(): void {
        $this->app->withServices($services ==> {
            $services->singleton<CookieJar>($container ==> {
                $jar = new CookieJar();
                if (!$container->bound<Repository>()) return $jar;
                $config = $container->get<Repository>();
                $path = $config->get('session.path', '/');
                $domain = $config->get('session.domain');
                $secure = $config->get('session.secure');
                $sameSite = $config->get('session.same_site');
                return $jar->setDefaultPathAndDomain(
                    $path is string ? $path : '/',
                    $domain is string ? $domain : null,
                    $secure is bool ? $secure : null,
                    $sameSite is string ? $sameSite : null,
                );
            });
            $services->bind<Factory>(
                $container ==> $container->get<CookieJar>(),
            );
            $services->bind<QueueingFactory>(
                $container ==> $container->get<CookieJar>(),
            );
        });
    }
}
