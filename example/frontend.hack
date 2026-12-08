namespace App;

use namespace Hacklar;
use namespace App\Models;

function frontendInertia(): \Laravel\Inertia\Inertia {
    return new \Laravel\Inertia\Inertia(
        setting('ASSET_DIRECTORY', __DIR__.'/public/build'),
        setting('INERTIA_DEV', '0') === '1',
        setting('INERTIA_SSR', '0') === '1' ? new Hacklar\CurlClient() : null,
        setting('INERTIA_SSR_URL', 'http://127.0.0.1:13714/render'),
        dict['appName' => setting('APP_NAME', 'Hacklar')],
        shape(
            'encrypt_history' => true,
            'asset_origin' => setting('VITE_DEV_ORIGIN', ''),
        ),
    );
}

function frontendRoutes(
    \Illuminate\Routing\Router $routes,
    Hacklar\Executor $db,
    Hacklar\BrowserForm $form,
    \Illuminate\Session\Middleware\StartSession $sessions,
    \Illuminate\Auth\SessionGuard<BrowserUser> $browser,
    \Illuminate\Cache\Repository $cache,
): void {
    $inertia = frontendInertia();
    $routes->addRoute(
        Hacklar\Method::GET,
        '/build/{asset...}',
        async $r ==>
            $inertia->asset($r->route()?->originalParameter('asset') ?? ''),
    );
    $routes->group(
        shape(
            'prefix' => '/app',
            'as' => 'app.',
            'middleware' => vec[
                (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==>
                    $sessions->handle($r, $next),
                \Laravel\Inertia\Inertia::redirects<>,
            ],
        ),
        $routes ==> {
            $routes->get('/', async $r ==> {
                $terms = ($r->query('q') |> $$ is string ? $$ : '');
                if (\HH\Lib\Str\length($terms) > 256)
                    throw new Hacklar\HttpError(
                        422,
                        'Search is limited to 256 bytes',
                    );
                $people = new \Laravel\Inertia\InertiaProp(async () ==> {
                    $rows = await directorySearch(
                        \Laravel\Tracing\TracedExecutor::wrap($db, $r->span),
                        $terms,
                    );
                    $list = vec[];
                    foreach ($rows as $row)
                        $list[] = shape(
                            'id' => (string)$row['id'],
                            'name' => $row['name'],
                        );
                    return $list;
                });
                $props = dict['people' => $people, 'query' => $terms];
                if (setting('BROADCAST_CONNECTION', 'database') === 'reverb') {
                    if ((await $browser->user($r)) is nonnull)
                        $props['announcement'] =
                            new \Laravel\Inertia\InertiaProp(
                                () ==> $cache->get('last-announcement'),
                                shape(
                                    'live' => shape(
                                        'listeners' => vec[shape(
                                            'channel' => shape(
                                                'type' =>
                                                    \Laravel\Inertia\LiveChannelType::PRIVATE,
                                                'name' => 'announcements',
                                            ),
                                            'events' => vec['Announcement'],
                                        )],
                                    ),
                                ),
                            );
                }
                return
                    await $inertia->page($r, 'Directory', $props, 200, $form);
            });
            $routes->addRoute(Hacklar\Method::GET, '/users/{id}', async $r ==> {
                $id = $r->route()?->originalParameter('id') ?? '';
                $user = null;
                if ((string)(int)$id === $id)
                    $user = await Models\Users::find(
                        \Laravel\Tracing\TracedExecutor::wrap($db, $r->span),
                        (int)$id,
                    );
                if ($user is null)
                    throw new Hacklar\HttpError(404, 'User not found');
                return await $inertia->page(
                    $r,
                    'Profile',
                    dict[
                        'name' => $user->getAttribute(#name),
                        'bio' => $user->getAttribute(#bio),
                    ],
                );
            });
        },
    );
}

function inertiaErrors(
    \Laravel\Inertia\Inertia $inertia,
    \Illuminate\Foundation\Exceptions\Handler $errors,
    bool $debug,
): void {
    $errors->renderAsyncUsing(async ($r, $error, $status) ==> {
        $inertiaVisit = ($r->headers['x-inertia'] ?? '') === 'true';
        if (
            (
                $r->path !== '/app' &&
                !\HH\Lib\Str\starts_with($r->path, '/app/')
            ) ||
            ($status >= 500 && $debug) ||
            (
                !$inertiaVisit &&
                $r->prefers(vec['application/json', 'text/html']) !==
                    'text/html'
            )
        ) return null;
        $message = $status >= 500 ? 'Server Error' : $error->getMessage();
        $response = await $inertia->page(
            $r,
            'Error',
            dict['error' => shape('status' => $status, 'message' => $message)],
            $status,
        );
        if ($error is Hacklar\HttpError)
            foreach ($error->headers as $name => $value)
                $response->headers[$name] = $value;
        return $response;
    });
}
