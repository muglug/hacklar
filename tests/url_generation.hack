namespace Hacklar\Test;

use namespace HH\Lib\Str;
use type Hacklar\Container\Container;
use type Hacklar\Contracts\Routing\UrlGenerator as UrlGeneratorContract;
use type Hacklar\Foundation\Application;
use type Hacklar\Http\{Request, Response};
use type Hacklar\Routing\{Router, UrlGenerator};
use type Hacklar\{ControllerAction, Method};

final class UrlFixtureController {}

function generic_urls(UrlGeneratorContract $urls): void {
    $request = new Request(
        'GET',
        '/search/',
        '',
        dict['Host' => 'incoming.example:8443'],
    );
    $request->rawQuery = 'tag=%2f&tag=two';
    $request->scheme = 'https';
    invariant(
        $urls->current($request) === 'http://configured.example:8080/search' &&
            $urls->to('/') === 'http://configured.example:8080' &&
            $urls->to('/reports?sort=new#summary', vec['July 2026', 'a/b']) ===
                'http://configured.example:8080/reports/July%202026/a%2Fb?sort=new#summary' &&
            $urls->secure('/status', vec['health check']) ===
                'https://configured.example:8080/status/health%20check',
        'Generic URLs use the configured origin and encode extra path segments before the query',
    );
    invariant(
        $urls->to(
            'https://outside.example/info?x=%20',
            vec['unused'],
            false,
        ) ===
            'https://outside.example/info?x=%20' &&
            $urls->to('mailto:docs@example.test') ===
                'mailto:docs@example.test' &&
            $urls->to('//static.example/app.css') ===
                '//static.example/app.css' &&
            $urls->to('#overview') === '#overview',
        'The generator preserves complete URL references',
    );
    invariant(
        $urls->query(
            '/reports?sort=old&keep=a+b&filter%5Bstatus%5D=old#section',
            dict[
                'sort' => 'recent',
                'filter' => dict['city' => 'New York', 'active' => true],
                'tag' => vec['one', 'two'],
                'null' => null,
            ],
            vec['2026'],
        ) ===
            'http://configured.example:8080/reports/2026?sort=recent&keep=a%20b&filter%5Bcity%5D=New%20York&filter%5Bactive%5D=1&tag%5B0%5D=one&tag%5B1%5D=two#section' &&
            $urls->query(
                'https://outside.example/?page=1#top',
                dict['page' => 2],
            ) ===
                'https://outside.example/?page=2#top' &&
            $urls->query('/reports?', dict[], vec[], true) ===
                'https://configured.example:8080/reports',
        'Query generation uses PHP merge order and RFC 3986 encoding',
    );
}

function root_and_asset_urls(UrlGenerator $urls): void {
    $request = new Request(
        'GET',
        '/reports',
        '',
        dict[
            'host' => 'incoming.example',
            'referer' => 'http://incoming.example/history/?q=test',
        ],
    );
    $request->rawQuery = 'sort=%2f+%20';
    invariant(
        $urls->full($request) ===
            'http://incoming.example/reports?sort=%2f+%20' &&
            UrlGenerator::previousPath($request) === '/history' &&
            UrlGenerator::previousPath(
                new Request('GET', '/', '', dict['host' => 'incoming.example']),
                '/elsewhere/?q=1#fragment',
            ) ===
                '/elsewhere',
        'Request full URLs keep the original query and previous paths keep only the local path',
    );

    $urls->useOrigin('http://public.example:8080/mount/index.php/');
    $urls->forceHttps();
    $urls->forceHttps(false);
    invariant(
        $urls->formatScheme() === 'https://' &&
            $urls->current($request) ===
                'https://public.example:8080/mount/index.php/reports' &&
            $urls->to('/status', vec[], false) ===
                'http://public.example:8080/mount/index.php/status' &&
            $urls->asset('/build/main.css') ===
                'https://public.example:8080/mount/build/main.css' &&
            $urls->assetFrom(
                'http://static.example/v2/index.php/',
                '/app.css',
            ) ===
                'https://static.example/v2/app.css',
        'Forced origins and schemes support mounted app paths while assets drop the front controller',
    );
    $urls->useAssetOrigin('http://cdn.example/release/');
    invariant(
        $urls->secureAsset('main.css') ===
            'http://cdn.example/release/main.css' &&
            $urls->asset('https://outside.example/a.js') ===
                'https://outside.example/a.js' &&
            $urls->assetFrom(
                'https://static.example/build/',
                '/app.css',
                false,
            ) ===
                'http://static.example/build/app.css',
        'A configured asset root has its own scheme and assetFrom accepts an explicit override',
    );
    $urls->useAssetOrigin(null);
    $urls->forceRootUrl(null);
    $urls->forceScheme(null);
    invariant(
        $urls->asset('main.css') === 'http://configured.example:8080/main.css',
        'Clearing generation overrides restores the configured application URL',
    );
}

async function action_urls(UrlGenerator $urls): Awaitable<void> {
    $action = new ControllerAction(
        nameof UrlFixtureController,
        'show',
        async $_ ==> new Response(200, 'controller'),
        vec[],
    );
    $app = Application::configure()
        ->withServices($services ==> $services->instance<UrlGenerator>($urls))
        ->withRouting(null, shape(
            'web' => (Router $router, Container $_services) ==> {
                $router->groupWith(
                    shape('domain' => '{tenant:slug}.example.test'),
                    (Router $group) ==> {
                        $group->get('/records/{record:slug}/{tab?}', $action);
                        $group->get('/duplicate/{record:slug}', $action);
                    },
                );
            },
        ))
        ->create();
    $parameters = dict['record' => 'release notes', 'page' => '2'];
    $urls->defaults(dict['tenant:slug' => 'docs']);
    $controller = tuple(nameof UrlFixtureController, 'show');
    $absolute = $app->action($controller, $parameters);
    invariant(
        $app->isBooted() &&
            $absolute ===
                'http://docs.example.test:8080/records/release%20notes?page=2' &&
            $app->action($controller, $parameters, false) ===
                '/records/release%20notes?page=2',
        'Action URLs load route files, use the first active route, and fill route defaults without a name',
    );
    invariant(
        $urls->setRootControllerNamespace('Hacklar\Test')
            ->getRootControllerNamespace() ===
            'Hacklar\Test' &&
            $app->action('UrlFixtureController@show', $parameters) ===
                $absolute &&
            $app->action(
                '\\Hacklar\Test\UrlFixtureController@show',
                $parameters,
            ) ===
                $absolute,
        'String actions can use either the configured controller namespace or an absolute name',
    );
    $response = await $app->handle(
        new Request(
            'GET',
            '/records/release%20notes',
            '',
            dict['host' => 'docs.example.test:8080'],
        ),
    );
    invariant(
        $response->body === 'controller',
        'The generated URL matches the registered controller',
    );

    $router = new Router();
    $definition = $router->get('/manual/{record}', $action);
    invariant(
        $urls->toRoute($definition, $parameters, false) ===
            '/manual/release%20notes?page=2',
        'toRoute formats a given route instance with the same parameter rules',
    );
    try {
        $app->action('Missing@show');
        invariant_violation('An unregistered action must fail');
    } catch (\InvalidArgumentException $error) {
        invariant(
            Str\contains($error->getMessage(), 'Hacklar\Test\Missing@show'),
            'The missing-action exception identifies the resolved controller method',
        );
    }
}

function signing_with_configured_root(UrlGenerator $urls): void {
    $router = new Router();
    $router->named(
        Method::GET,
        'dashboard',
        '/dashboard',
        async $_ ==> new Response(200, 'ok'),
    );
    $urls->useOrigin('http://public.example/mount');
    $urls->forceHttps();
    $url = $urls->signedRoute($router, 'dashboard');
    $request = new Request(
        'GET',
        '/mount/dashboard',
        '',
        dict['host' => 'public.example'],
    );
    $request->scheme = 'https';
    $request->rawQuery = Str\split($url, '?', 2)[1];
    invariant(
        Str\starts_with(
            $url,
            'https://public.example/mount/dashboard?signature=',
        ) &&
            $urls->hasValidSignature($request),
        'Configured root and scheme agree with verification for an absolute signed path',
    );
    $request->path = '/dashboard';
    invariant(
        !$urls->hasValidSignature($request),
        'The mount prefix is part of the signed path',
    );
}

<<__EntryPoint>>
async function url_generation_tests(): Awaitable<void> {
    $urls = new UrlGenerator('http://configured.example:8080', 'url-test');
    generic_urls($urls);
    root_and_asset_urls($urls);
    await action_urls($urls);
    signing_with_configured_root($urls);
    echo "Generic, asset, and action URLs passed\n";
}
