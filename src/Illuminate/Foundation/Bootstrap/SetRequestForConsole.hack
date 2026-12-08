namespace Illuminate\Foundation\Bootstrap;

use namespace HH\Lib\Dict;
use type Illuminate\Contracts\Config\Repository;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\Request;

/**
 * Laravel's SetRequestForConsole: binds a GET request for app.url (the
 * bound config repository's, else APP_URL, else http://localhost) so
 * console code can generate URLs.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's bootstrapper is extensible. */
class SetRequestForConsole extends \Hacklar\Bootstrapper {
    // Bootstrap the given application.
    <<__Override>>
    public function bootstrap(Application $app): void {
        $env = \getenv('APP_URL');
        $uri = $env is string && $env !== '' ? $env : 'http://localhost';
        if ($app->bound<Repository>()) {
            $configured = $app->make<Repository>()->get('app.url', $uri);
            if ($configured is string) $uri = $configured;
        }

        $parsed = \parse_url($uri);
        $components = $parsed is KeyedContainer<_, _> ? dict($parsed) : dict[];

        $server = dict[];
        $path = $components['path'] ?? null;
        if ($path is string)
            $server = Dict\merge($server, dict[
                'SCRIPT_FILENAME' => $path,
                'SCRIPT_NAME' => $path,
            ]);

        $app->instance<Request>(
            Request::create($uri, 'GET', dict[], dict[], dict[], $server),
        );
    }
}
