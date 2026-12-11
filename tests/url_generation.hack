namespace Hacklar\Test;

use namespace HH\Lib\Str;
use type HH\Lib\Ref;
use type Illuminate\Container\Container;
use type Illuminate\Contracts\Routing\UrlGenerator as UrlGeneratorContract;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Middleware\ValidateSignature;
use type Illuminate\Routing\{Route, Router, UrlGenerator};
use type Hacklar\{Clock, ControllerAction, Method};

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
        async $_ ==> new Response('controller', 200),
        vec[],
    );
    $app = Application::configure()
        ->withServices($services ==> $services->instance<UrlGenerator>($urls))
        ->withRouting(null, shape(
            'web' => (Router $router, Container $_services) ==> {
                $router->group(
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
        async $_ ==> new Response('ok', 200),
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

async function formatted_urls(): Awaitable<void> {
    $urls = new UrlGenerator('http://base.example', 'format-key');
    $urls->formatHostUsing((string $root, ?Route $route) ==> {
        $canonical = $route?->getMetadata('canonical_root');
        return $canonical is string ? $canonical : $root;
    })
        ->formatPathUsing(
            (string $path, ?Route $route) ==>
                $route?->getName() === 'private.link'
                    ? '/public'.$path
                    : '/v2'.$path,
        );
    $formatPath = $urls->pathFormatter();
    $manual = (
        new Route(
            vec[Method::GET],
            '/manual',
            async $_ ==> new Response('', 200),
        )
    )->setMetadata(dict['canonical_root' => 'https://manual.example']);
    invariant(
        $urls->format('http://custom.example', 'manual') ===
            'http://custom.example/v2/manual' &&
            $urls->format('http://custom.example', '/manual', $manual) ===
                'https://manual.example/v2/manual' &&
            $urls->to('/search?q=a%20b#top') ===
                'http://base.example/v2/search?q=a%20b#top' &&
            $urls->asset('/app.css') === 'http://base.example/app.css' &&
            $formatPath('/manual', null) === '/v2/manual',
        'Formatting applies to the URL path, before query and fragment, while asset roots stay separate',
    );

    $validate = new ValidateSignature($urls);
    $app = Application::configure()
        ->withServices($services ==> $services->instance<UrlGenerator>($urls))
        ->withRouting((Router $router, Container $_services) ==> {
            $canonical = dict['canonical_root' => 'https://canonical.example'];
            $router->named(
                Method::GET,
                'private.link',
                '/pages/{page}',
                async $_ ==> new Response('internal', 200),
            )
                ->setMetadata($canonical);
            $router->named(
                Method::GET,
                'public.link',
                '/public/pages/{page}',
                async $_ ==> new Response('public', 200),
                vec[$validate->absolute()],
            )
                ->setMetadata($canonical);
        })
        ->create();
    $parameters = dict['page' => 'July 2026'];
    $link = $app->signedRoute('private.link', $parameters, 2000000000);
    list($target, $query) = Str\split($link, '?', 2);
    invariant(
        $target === 'https://canonical.example/public/pages/July%202026' &&
            $app->route('private.link', $parameters, false) ===
                '/public/pages/July%202026',
        'Named formatters receive route metadata and relative links use the formatted path',
    );
    $request = new Request(
        'GET',
        '/public/pages/July%202026',
        '',
        dict['host' => 'canonical.example'],
    );
    $request->scheme = 'https';
    $request->rawQuery = $query;
    $matched = await $app->handle($request);
    $forged = clone $request;
    $forged->headers['host'] = 'base.example';
    $rejected = await $app->handle($forged);
    invariant(
        $matched->body === 'public' && $rejected->status === 403,
        'The signature accepts the formatted request URL and rejects a different authority',
    );

    $urls->formatPathUsing(
        (string $path, ?Route $_route) ==> $path.'?unexpected=1',
    );
    try {
        $urls->to('/invalid');
        invariant_violation('A path formatter must not inject query arguments');
    } catch (\HH\InvariantException $error) {
        invariant(
            Str\contains($error->getMessage(), 'without a query or fragment'),
            'Invalid formatter output fails before a URL can be returned',
        );
    }
    invariant(
        $urls->formatHostUsing(null)->formatPathUsing(null)->to('/search') ===
            'http://base.example/search',
        'Clearing formatters restores normal generation',
    );
}

function route_name_fallback(): void {
    $clock = new Clock('UTC', 1000);
    $urls =
        new UrlGenerator('https://main.example', 'fallback-key', vec[], $clock);
    $router = new Router();
    $router->named(
        Method::GET,
        'known',
        '/registered/{item}',
        async $_ ==> new Response('', 200),
    );
    $calls = new Ref<vec<dict<string, string>>>(vec[]);
    $urls = $urls->resolveMissingNamedRoutesUsing(
        (string $name, dict<string, string> $parameters, bool $absolute) ==> {
            $calls->value[] = $parameters;
            if ($name !== 'legacy') return null;
            $target = ($absolute ? 'https://main.example' : '').'/archive';
            $query =
                \http_build_query($parameters, '', '&', \PHP_QUERY_RFC3986);
            return $query === '' ? $target : $target.'?'.$query;
        },
    );
    invariant(
        $urls->route($router, 'known', dict['item' => '1']) ===
            'https://main.example/registered/1' &&
            $calls->value === vec[],
        'A registered route bypasses the missing route resolver',
    );
    try {
        $urls->route($router, 'known');
        invariant_violation('Missing path parameters must fail');
    } catch (\HH\InvariantException $error) {
        invariant(
            $calls->value === vec[] &&
                Str\contains($error->getMessage(), 'URL parameter item'),
            'Malformed parameters do not fall back',
        );
    }
    invariant(
        $urls->route($router, 'legacy', dict['item' => '2020'], false) ===
            '/archive?item=2020',
        'A missing name can return a relative URL from the resolver',
    );
    $link = $urls->temporarySignedRoute(
        $router,
        'legacy',
        30,
        dict['item' => '2020'],
    );
    $request =
        new Request('GET', '/archive', '', dict['host' => 'main.example']);
    $request->scheme = 'https';
    $request->rawQuery = Str\split($link, '?', 2)[1];
    $signature = \hash_hmac(
        'sha256',
        'https://main.example/archive?expires=1030&item=2020',
        'fallback-key',
    ) as string;
    invariant(
        $calls->value ===
            vec[
                dict['item' => '2020'],
                dict['expires' => '1030', 'item' => '2020'],
                dict[
                    'expires' => '1030',
                    'item' => '2020',
                    'signature' => $signature,
                ],
            ] &&
            $urls->hasValidSignature($request),
        'A signed fallback receives the expiry first and then the signature',
    );
    try {
        $urls->route($router, 'unknown');
        invariant_violation('A declined fallback must fail');
    } catch (\HackCompat\Routing\RouteNotFoundException $error) {
        invariant(
            $error->getMessage() === 'Route [unknown] not defined.',
            'A declined fallback preserves the lookup error',
        );
    }
}

function signing_key_resolvers(): void {
    $original = new UrlGenerator('http://main.example', 'configured');
    $router = new Router();
    $router->named(
        Method::GET,
        'archive',
        '/archive',
        async $_ ==> new Response('', 200),
    );
    $old = $original->signedRoute($router, 'archive');
    $keys = new Ref<vec<string>>(vec['first']);
    $clone = $original->withKeyResolver(() ==> $keys->value);
    $first = $clone->signedRoute($router, 'archive');
    $keys->value = vec['second', 'first'];
    $request =
        new Request('GET', '/archive', '', dict['host' => 'main.example']);
    $request->rawQuery = Str\split($first, '?', 2)[1];
    invariant(
        $clone->hasValidSignature($request) &&
            !$original->hasValidSignature($request) &&
            $original->signedRoute($router, 'archive') === $old,
        'A cloned generator resolves current and previous keys without changing the original',
    );
    $next = $clone->signedRoute($router, 'archive');
    $request->rawQuery = Str\split($next, '?', 2)[1];
    invariant(
        $next !== $first &&
            $clone->setKeyResolver(() ==> 'second')
                ->hasValidSignature($request) &&
            !$clone->setKeyResolver(null)->hasValidSignature($request),
        'A string key can replace the ring and clearing the resolver restores configured keys',
    );
    $clone->setKeyResolver(() ==> vec[]);
    try {
        $clone->signedRoute($router, 'archive');
        invariant_violation('An empty signing key ring must fail');
    } catch (\HH\InvariantException $error) {
        invariant(
            $error->getMessage() === 'A signing key is required',
            'The resolved ring must contain a key',
        );
    }
}

function redirector_urls(): void {
    $urls = new UrlGenerator('http://app.example', 'redirect-key');
    $router = new Router();
    $router->get('/posts/{post}', async $_ ==> new Response('', 200))
        ->name('posts.show');
    $router->get(
        '/fixture',
        new ControllerAction(
            nameof UrlFixtureController,
            'index',
            async $_ ==> new Response('', 200),
            vec[],
        ),
    );
    $request = new Request('GET', '/posts/3?draft=1');
    $redirect = new \Illuminate\Routing\Redirector($request, $urls, $router);
    $headers = dict['X-Redirect' => 'yes'];
    $location = (Response $response): string ==>
        ($response->headers['X-Redirect'] ?? '') === 'yes'
            ? $response->headers['Location'] ?? ''
            : '';
    $signed = $location(
        $redirect->signedRoute(
            'posts.show',
            dict['post' => '4'],
            null,
            303,
            $headers,
        ),
    );
    $temporary = $location(
        $redirect->temporarySignedRoute(
            'posts.show',
            60,
            dict['post' => '5'],
            307,
            $headers,
        ),
    );
    invariant(
        $location($redirect->refresh(303, $headers)) === '/posts/3' &&
            $location(
                $redirect->away('https://elsewhere.example/x', 302, $headers),
            ) ===
                'https://elsewhere.example/x' &&
            $location($redirect->secure('/account', 301, $headers)) ===
                'https://app.example/account' &&
            $location(
                $redirect->route(
                    'posts.show',
                    dict['post' => '9'],
                    302,
                    $headers,
                ),
            ) ===
                'http://app.example/posts/9' &&
            $location(
                $redirect->action(
                    tuple(nameof UrlFixtureController, 'index'),
                    dict[],
                    302,
                    $headers,
                ),
            ) ===
                'http://app.example/fixture' &&
            Str\starts_with($signed, 'http://app.example/posts/4?signature=') &&
            Str\contains($temporary, 'expires=') &&
            $redirect->getUrlGenerator() === $urls,
        'Redirects go to the current path, other hosts, secure paths and routes',
    );
}

<<__EntryPoint>>
async function url_generation_tests(): Awaitable<void> {
    $urls = new UrlGenerator('http://configured.example:8080', 'url-test');
    generic_urls($urls);
    root_and_asset_urls($urls);
    await action_urls($urls);
    signing_with_configured_root($urls);
    await formatted_urls();
    route_name_fallback();
    signing_key_resolvers();
    redirector_urls();
    echo "Generic, asset, action, and customized URLs passed\n";
}
