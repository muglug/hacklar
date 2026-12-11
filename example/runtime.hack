namespace App;

use namespace Hacklar;
use type App\Views\{home, login};

/**
 * Laravel's broadcasting config from the environment. BROADCAST_CONNECTION
 * picks database (the default: lara_broadcasts, read by /broadcast/{channel}
 * and /events), reverb (REVERB_URL, or REVERB_SCHEME, REVERB_HOST and
 * REVERB_PORT, with REVERB_APP_ID, REVERB_APP_KEY and REVERB_APP_SECRET),
 * log, or null (also named discard).
 */
function broadcastManager(
    \Illuminate\Container\Container $services,
    \Illuminate\Database\Connection $db,
): \Illuminate\Broadcasting\BroadcastManager {
    $scheme = setting('REVERB_SCHEME', 'http');
    $host = setting('REVERB_HOST', '127.0.0.1');
    $port = setting('REVERB_PORT', '6001');
    $url = setting('REVERB_URL', '');
    if ($url !== '') {
        $parsed = \parse_url($url);
        if ($parsed is KeyedContainer<_, _>) {
            $parts = dict($parsed);
            $scheme = (string)($parts['scheme'] ?? $scheme);
            $host = (string)($parts['host'] ?? $host);
            $port =
                (string)($parts['port'] ?? ($scheme === 'https' ? 443 : 80));
        }
    }
    $manager = new \Illuminate\Broadcasting\BroadcastManager(
        $services,
        shape(
            'default' => setting('BROADCAST_CONNECTION', 'database'),
            'connections' => dict[
                'reverb' => shape(
                    'driver' => 'reverb',
                    'key' => setting('REVERB_APP_KEY', ''),
                    'secret' => setting('REVERB_APP_SECRET', ''),
                    'app_id' => setting('REVERB_APP_ID', ''),
                    'options' => shape(
                        'host' => $host,
                        'port' => (int)$port,
                        'scheme' => $scheme,
                        'useTLS' => $scheme === 'https',
                    ),
                ),
                'database' => shape('driver' => 'database'),
                'log' => shape('driver' => 'log'),
                'discard' => shape('driver' => 'null'),
            ],
        ),
    );
    // With Reverb configured, browsers subscribe through it, so it signs the
    // channel authorization; the database stores the events.
    $manager->extend('database', ($_, $_) ==> {
        $sockets = null;
        if (setting('REVERB_APP_KEY', '') !== '') {
            $reverb = $manager->connection('reverb');
            if ($reverb is \Illuminate\Broadcasting\Broadcasters\Broadcaster)
                $sockets = $reverb;
        }
        return new DatabaseBroadcaster($db, $sockets);
    });
    $manager->extend(
        'log',
        ($_, $_) ==>
            new \Illuminate\Broadcasting\Broadcasters\LogBroadcaster(logger()),
    );
    broadcastChannels($manager);
    return $manager;
}

/**
 * The channels a signed-in browser may join: the private and presence
 * announcements channels, and its own user-<hash> channel. Presence
 * members are identified by an opaque hash of the principal.
 */
function broadcastChannels(
    \Illuminate\Broadcasting\BroadcastManager $manager,
): void {
    $manager->channel(
        'announcements',
        async ($user, $_) ==> $user is BrowserUser
            ? dict['id' => $user->getAuthIdentifierForBroadcasting()]
            : false,
    );
    $manager->channel(
        'user-{member}',
        async ($user, $parameters) ==> $user is BrowserUser &&
            ($parameters['member'] ?? '') ===
                $user->getAuthIdentifierForBroadcasting(),
    );
}

// The container's broadcasting factory, or one built from the environment.
function broadcasting(
    \Illuminate\Database\Connection $db,
): \Illuminate\Contracts\Broadcasting\Factory {
    $services = \Illuminate\Container\Container::getInstance();
    return $services->bound<\Illuminate\Contracts\Broadcasting\Factory>()
        ? $services->get<\Illuminate\Contracts\Broadcasting\Factory>()
        : broadcastManager($services, $db);
}

function runtimeRoutes(
    \Illuminate\Routing\Router $routes,
    \Illuminate\Container\Container $services,
): void {
    $browser = $services->get<\Illuminate\Auth\SessionGuard<BrowserUser>>();
    frontendRoutes(
        $routes,
        $services->get<\Illuminate\Database\DatabaseManager>()
            ->connection('default'),
        $services->get<Hacklar\BrowserForm>(),
        $services->get<\Illuminate\Session\Middleware\StartSession>(),
        $browser,
        $services->get<\Illuminate\Cache\Repository>(),
    );
    $auth = $services->get<Hacklar\BrowserAuth>();
    $sessions = $services->get<\Illuminate\Session\Middleware\StartSession>();
    $csrf = new \Illuminate\Foundation\Http\Middleware\PreventRequestForgery();
    $routes->get(
        '/csrf-cookie',
        $r ==> $sessions->handle(
            $r,
            $session ==> $csrf->handle($session, async $request ==> {
                await $browser->user($request);
                return new \Illuminate\Http\Response('', 204);
            }),
        ),
    );
    $tokens = new Hacklar\ApiTokens(
        $services->get<\Illuminate\Database\Connection>(),
    );
    $guard =
        new \Illuminate\Auth\TokenGuard($token ==> $tokens->resolve($token));
    $routes->named(
        Hacklar\Method::GET,
        'api.me',
        '/api/me',
        async $r ==>
            \Illuminate\Http\Response::json(shape('user' => $r->principal)),
        vec[
            (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==>
                $guard->handle($r, $next),
        ],
    );
    $routes->named(
        Hacklar\Method::GET,
        'shared.profile',
        '/shared/profiles/{name}',
        async $r ==> {
            $services->get<\Illuminate\Routing\UrlGenerator>()->verify($r);
            return \Illuminate\Http\Response::json(
                shape('name' => $r->route()?->originalParameter('name') ?? ''),
            );
        },
    );
    $routes->named(
        Hacklar\Method::POST,
        'workflow.resume',
        '/workflow/{id}/resume/{signal}',
        async $r ==> {
            $services->get<\Illuminate\Routing\UrlGenerator>()->verify($r);
            $value = $r->json()['value'] ?? null;
            if (!($value is string))
                throw new Hacklar\HttpError(422, 'Expected a string value');
            try {
                await $services->get<Hacklar\JobQueue>()
                    ->signalWorkflow(
                        $r->route()?->originalParameter('id') ?? '',
                        $r->route()?->originalParameter('signal') ?? '',
                        $value,
                    );
            } catch (\Laravel\Workflow\WorkflowCancelled $_) {
                throw new Hacklar\HttpError(409, 'Workflow is cancelled');
            }
            return new \Illuminate\Http\Response(
                '',
                204,
                dict['Cache-Control' => 'no-store'],
            );
        },
    );
    $routes->named(
        Hacklar\Method::POST,
        'workflow.token.resume',
        '/workflow/token/{id}',
        async $r ==> {
            $services->get<\Illuminate\Routing\UrlGenerator>()->verify($r);
            $value = $r->json()['value'] ?? null;
            if (!($value is string))
                throw new Hacklar\HttpError(422, 'Expected a string value');
            $token = ($r->query('token') |> $$ is string ? $$ : '');
            $digest = ($r->query('value_hash') |> $$ is string ? $$ : '');
            $request = ($r->query('request_id') |> $$ is string ? $$ : '');
            if (
                $token === '' ||
                $digest === '' ||
                $request === '' ||
                !\hash_equals($digest, \hash('sha256', $value) as string)
            ) throw new Hacklar\HttpError(403, 'Invalid workflow callback');
            $result = await $services->get<Hacklar\JobQueue>()
                ->resumeWorkflow(
                    $token,
                    $value,
                    $request,
                    $r->route()?->originalParameter('id') ?? '',
                );
            if (
                $result['status'] ===
                    \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND
            )
                throw new Hacklar\HttpError(
                    404,
                    'Workflow token has no matching owner',
                );
            return new \Illuminate\Http\Response(
                '',
                204,
                dict['Cache-Control' => 'no-store'],
            );
        },
    );
    $routes->named(
        Hacklar\Method::POST,
        \Laravel\Workflow\WorkflowWebhook::ROUTE,
        \Laravel\Workflow\WorkflowWebhook::PATH,
        async $request ==> {
            $result = await \Laravel\Workflow\WorkflowWebhook::accept(
                $request,
                $services->get<\Illuminate\Routing\UrlGenerator>(),
                $services->get<Hacklar\JobQueue>(),
            );
            if (
                $result['status'] ===
                    \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND
            )
                throw new Hacklar\HttpError(
                    404,
                    'Workflow token has no matching owner',
                );
            return new \Illuminate\Http\Response(
                '',
                202,
                dict['Cache-Control' => 'no-store'],
            );
        },
    );
    foreach (
        dict[
            'storage.download' => Hacklar\Method::GET,
            'storage.upload' => Hacklar\Method::PUT,
        ] as $name => $method
    ) {
        $routes->named(
            $method,
            $name,
            '/storage/'.
            ($method === Hacklar\Method::PUT ? 'upload' : 'download').
            '/{key}',
            async $r ==> {
                $services->get<\Illuminate\Routing\UrlGenerator>()->verify($r);
                $name = ($r->query('disk') |> $$ is string ? $$ : '');
                $disk = $name === ''
                    ? $services->get<
                        \Illuminate\Contracts\Filesystem\Filesystem,
                    >()
                    : storageDisk(
                        $services->get<
                            \Illuminate\Filesystem\FilesystemManager,
                        >(),
                        $name,
                    );
                $key = $r->route()?->originalParameter('key') ?? '';
                if ($method === Hacklar\Method::PUT) {
                    $limit = \Illuminate\Support\Env::integer(
                        'STORAGE_UPLOAD_LIMIT',
                        10485760,
                    );
                    $declared = $r->headers['content-length'] ?? null;
                    if ($declared is nonnull && (int)$declared > $limit)
                        throw new Hacklar\HttpError(413, 'File is too large');
                    await $disk->writeStream($key, $r->bodyStream(), $limit);
                    return new \Illuminate\Http\Response('', 204);
                }
                $source = await $disk->readStream($key);
                if ($source is null)
                    throw new Hacklar\HttpError(404, 'File not found');
                return \Illuminate\Http\Response::fromHandle($source, dict[
                    'Content-Type' => 'application/octet-stream',
                    'Content-Disposition' => 'attachment',
                    'X-Content-Type-Options' => 'nosniff',
                    'Cache-Control' => 'private, no-store',
                ]);
            },
        );
    }
    $routes->addRoute(Hacklar\Method::POST, '/uploads', async $r ==> {
        await $browser->requireUser($r);
        $file = $r->file('document');
        if ($file is null)
            throw new Hacklar\HttpError(422, 'A document is required');
        $limit = 2 * 1024 * 1024;
        if ($file->getSize() > $limit)
            throw new Hacklar\HttpError(413, 'Uploaded file is too large');
        $dimensions = \HH\Lib\Str\starts_with($file->getMimeType(), 'image/')
            ? $file->boundedDimensions(4096, 4096, 12000000)
            : null;
        $key = await $file->storeVerified(
            $services->get<\Illuminate\Contracts\Filesystem\Filesystem>(),
            $limit,
            dict[
                'image/png' => 'png',
                'image/jpeg' => 'jpg',
                'image/webp' => 'webp',
                'text/plain' => 'txt',
            ],
        );
        return \Illuminate\Http\Response::json(
            shape(
                'key' => $key,
                'name' => $file->getClientOriginalName(),
                'dimensions' => $dimensions,
            ),
            201,
        );
    });
    $routes->get('/profile/share', async $r ==> {
        $user = await $browser->requireUser($r);
        $url = $services->get<\Illuminate\Routing\UrlGenerator>()
            ->temporarySignedRoute(
                $routes,
                'shared.profile',
                300,
                dict['name' => $user->id],
            );
        return new \Illuminate\Http\Response($url, 200, dict[
            'Cache-Control' => 'private, no-store',
            'Content-Type' => 'text/plain',
        ]);
    });
    $routes->fallback(async $r ==> {
        if (setting('FILESYSTEM_ENCRYPT', '0') !== '1') {
            $mounted = await $services
                ->get<\Illuminate\Filesystem\FilesystemManager>()
                ->publicResponse($r);
            if ($mounted is nonnull) return $mounted;
        }
        if ($r->path === '/app' || \HH\Lib\Str\starts_with($r->path, '/app/'))
            throw new Hacklar\HttpError(404, 'Not found');
        return \Illuminate\Http\Response::json(
            shape('message' => 'Not found'),
            404,
        );
    });
    $routes->named(
        Hacklar\Method::GET,
        'profile',
        '/profiles/{name}',
        async $r ==> {
            $name = $r->route()?->originalParameter('name') as string;
            return \Illuminate\Http\Response::json(shape(
                'name' => $name,
                'url' => $routes->url('profile', dict['name' => $name]),
            ));
        },
        vec[async (\Illuminate\Http\Request $r, \HackCompat\Handler $next) ==> {
            $gate = (new \Illuminate\Auth\Access\Gate<string>(() ==> null))
                ->define(
                    'view-profile',
                    ($identity, $name) ==> $identity === $name,
                );
            $user = await $browser->requireUser($r);
            $gate->forUser($user->id)
                ->authorize(
                    'view-profile',
                    $r->route()?->originalParameter('name') ?? '',
                );
            return await $next($r);
        }],
    );
    $routes->get(
        '/',
        $r ==> Hacklar\View::page(
            (new \Laravel\Head\Head('Hacklar'))->meta(
                'og:title',
                'Hacklar',
                true,
            ),
            <home
                title={($r->query('title') |> $$ is string ? $$ : 'Hacklar')}
                directory-url="/app"
            />,
        ),
    );
    $routes->addRoute(
        Hacklar\Method::POST,
        '/slack/interactions',
        async $r ==> {
            $secret = setting('SLACK_SIGNING_SECRET', '');
            if ($secret === '') throw new Hacklar\HttpError(404, 'Not found');
            return await slackBot(
                new Hacklar\CurlClient(),
                $services->get<Hacklar\Clock>(),
            )->interactions($r);
        },
    );
    $services->get<\Illuminate\Broadcasting\BroadcastManager>()
        ->routes(
            shape(
                'middleware' => vec[
                    async (
                        \Illuminate\Http\Request $r,
                        \HackCompat\Handler $next,
                    ): Awaitable<\Illuminate\Http\Response> ==> {
                        $user = await $browser->requireUser($r);
                        $r->setUserResolver(() ==> $user);
                        return await $next($r);
                    },
                ],
            ),
            $routes,
        );
    $routes->addRoute(
        Hacklar\Method::GET,
        '/broadcast/{channel}',
        async $r ==> {
            $user = await $browser->requireUser($r);
            $channel = $r->route()?->originalParameter('channel') ?? '';
            $policy = new Hacklar\Ability<string, string>(
                async ($identity, $name) ==> $identity is nonnull &&
                    (
                        $name === 'announcements' ||
                        $name === 'user-'.(\hash('sha256', $identity) as string)
                    )
                    ? null
                    : new Hacklar\HttpError(403, 'Forbidden'),
            );
            await $policy->authorize($user->id, $channel);
            $after = $r->query['after'] ?? '0';
            if ((string)(int)$after !== $after || (int)$after < 0)
                throw new Hacklar\HttpError(422, 'Invalid event cursor');
            $events = await (
                new DatabaseBroadcaster(
                    $services->get<\Illuminate\Database\Connection>(),
                )
            )->records($channel, (int)$after);
            $response = \Illuminate\Http\Response::json($events);
            $response->headers['Cache-Control'] = 'private, no-store';
            return $response;
        },
    );
    $routes->get('/events', async $r ==> {
        await $browser->requireUser($r);
        $broadcast = new DatabaseBroadcaster(
            $services->get<\Illuminate\Database\Connection>(),
        );
        return await $broadcast->stream(
            'announcements',
            (int)($r->headers['last-event-id'] ?? 0),
        );
    });
    $routes->get(
        '/login',
        $r ==> $browser->redirectIfAuthenticated(
            $r,
            async $r ==> {
                $token = Hacklar\FormToken::issue($r);
                $providers = dict[];
                foreach (
                    dict[
                        'github' => 'GitHub',
                        'google' => 'Google',
                        'microsoft' => 'Microsoft',
                    ] as $key => $label
                ) {
                    $prefix = \HH\Lib\Str\uppercase($key);
                    if (
                        setting($prefix.'_CLIENT_ID', '') !== '' &&
                        setting($prefix.'_CLIENT_SECRET', '') !== ''
                    )
                        $providers[$key] = $label;
                }
                $page = await Hacklar\View::page(
                    new \Laravel\Head\Head('Sign in'),
                    <login token={$token} providers={$providers} />,
                );
                $page->headers['Cache-Control'] = 'no-store';
                return $page;
            },
            '/me',
        ),
    );
    $routes->addRoute(Hacklar\Method::POST, '/login', async $r ==> {
        $form = $r->getContentTypeFormat() === 'form';
        if ($form) Hacklar\FormToken::verify($r);
        else if (($r->headers['x-lara-login'] ?? '') !== '1')
            throw new Hacklar\HttpError(403, 'Login header required');
        $limiter = $services->get<\Illuminate\Cache\RateLimiter>();
        $limitKey = 'login:'.$r->remoteAddress;
        if (await $limiter->tooManyAttempts($limitKey, 15)) {
            throw new \Illuminate\Http\Exceptions\ThrottleRequestsException(
                'Too many login attempts',
                null,
                dict[
                    'Retry-After' =>
                        (string)(await $limiter->availableIn($limitKey)),
                    'X-RateLimit-Limit' => '15',
                    'X-RateLimit-Remaining' => '0',
                ],
            );
        }
        await $limiter->hit($limitKey, 300);
        $remaining = await $limiter->remaining($limitKey, 15);
        $input = $r->array();
        $password = $input['password'] ?? null;
        $remember = ($input['remember'] ?? false) === true ||
            ($form && ($input['remember'] ?? '') === '1');
        if (
            ($input['email'] ?? null) is nonnull &&
            (!$form || ($input['email'] ?? '') !== '')
        ) {
            if (!($password is string))
                throw new Hacklar\HttpError(401, 'Invalid credentials');
            $response = await accountGuard($services)
                ->attempt(
                    $r,
                    dict[
                        'email' => accountEmail($input['email'] ?? null),
                        'password' => $password,
                    ],
                    $remember,
                );
            if ($response is null)
                throw new Hacklar\HttpError(401, 'Invalid credentials');
        } else {
            $hash = setting('EXAMPLE_PASSWORD_HASH', '');
            if (
                $hash === '' ||
                !($password is string) ||
                !\Hacklar\Hashing::configured()->check($password, $hash)
            )
                throw new Hacklar\HttpError(401, 'Invalid credentials');
            $response = await $auth->login($r, 'admin', $remember);
        }
        if ($form) {
            $response->status = 303;
            $response->body = '';
            $response->headers['Location'] = $auth->intended($r, '/me');
        }
        $response->headers['X-RateLimit-Limit'] = '15';
        $response->headers['X-RateLimit-Remaining'] = (string)$remaining;
        return $response;
    });
    $routes->addRoute(
        Hacklar\Method::GET,
        '/me',
        ($r) ==> $browser->authenticate(
            $r,
            async $request ==> {
                $user = $request->user<BrowserUser>() as nonnull;
                $response = \Illuminate\Http\Response::json(
                    shape('user' => $user->email ?? $user->id),
                );
                $csrf = $request->csrfToken as nonnull;
                $response->headers['X-CSRF-Token'] = $csrf;
                $response->headers['Cache-Control'] = 'private, no-store';
                return $response;
            },
        ),
    );
    $routes->addRoute(Hacklar\Method::POST, '/logout', async $r ==> {
        $response = await $auth->logout($r);
        if (($r->headers['x-inertia'] ?? '') === 'true') {
            \Laravel\Inertia\Inertia::clearHistory($r);
            $response->status = 303;
            $response->headers['Location'] = '/app';
        }
        return $response;
    });
}

function queueConnections(): \Hacklar\QueueConnections {
    $connections = new \Hacklar\QueueConnections(
        setting('QUEUE_CONNECTION', 'database'),
        setting('QUEUE_NAME', 'default'),
    );
    $connections->add(
        'redis',
        (\Illuminate\Database\Connection $_db, string $lane, bool $_short) ==>
            new \Illuminate\Queue\RedisQueue(redis(), $lane),
    );
    foreach (
        Hacklar\CloudQueue::object(setting('REDIS_QUEUE_CONNECTIONS', '{}')) as
            $name => $raw
    ) {
        $name = $name as string;
        $config = $raw as dict<_, _>;
        $url = ($config['url'] ?? null) as ?string;
        $prefix = (
            $config['prefix'] ?? setting('REDIS_PREFIX', 'larahack:').$name.':'
        ) as string;
        $connections->add(
            $name,
            (
                \Illuminate\Database\Connection $_db,
                string $lane,
                bool $_short,
            ) ==> new \Illuminate\Queue\RedisQueue(
                $url is null
                    ? redis($prefix)
                    : \Illuminate\Redis\Connections\Connection::fromUrl(
                        $url,
                        0,
                        $prefix,
                    ),
                $lane,
            ),
            ($config['queue'] ?? null) as ?string,
        );
    }
    foreach (vec['sqs', 'cloud'] as $driver)
        $connections->add(
            $driver,
            (\Illuminate\Database\Connection $db, string $lane, bool $short) ==>
                sqsTransport($db, $driver, $lane, $short),
        );
    packages()->queueConnections($connections);
    return $connections;
}

function sqsTransport(
    \Illuminate\Database\Connection $db,
    string $driver,
    string $lane,
    bool $shortPoll,
): \Illuminate\Queue\SqsQueue {
    $config = dict[];
    $agent = dict[];
    if ($driver === 'cloud') {
        $description = Hacklar\CloudQueue::object(
            setting('LARAVEL_CLOUD_MANAGED_QUEUES_CONFIG', ''),
        );
        $config = ($description['connection'] ?? null) as dict<_, _>;
        $agent = ($description['agent'] ?? dict[]) as dict<_, _>;
    }
    $region = ($config['region'] ?? awsRegion()) as string;
    $endpoint = setting(
        'AWS_ENDPOINT_URL_SQS',
        'https://sqs.'.$region.'.amazonaws.com',
    );
    $cloud = null;
    $http = awsClient($endpoint, $region, 'sqs', 30);
    $urls = Hacklar\CloudQueue::object(setting('SQS_QUEUE_URLS', '{}'));
    $url = (
        $urls[$lane] ??
        ($lane === 'default' ? setting('SQS_QUEUE_URL', '') : '')
    ) as string;
    $over = ($config['overflow'] ?? dict[]) as dict<_, _>;
    $cloudMode = $driver === 'cloud';
    $prefix = $cloudMode ? 'CLOUD_QUEUE_OVERFLOW_' : 'SQS_OVERFLOW_';
    if ($cloudMode) {
        $queue = $lane === 'default'
            ? ($config['queue'] ?? 'default') as string
            : $lane;
        $suffix = ($config['suffix'] ?? '') as string;
        $base = ($config['prefix'] ?? '') as string;
        if ($url === '') {
            if (\HH\Lib\Str\starts_with($queue, 'https://')) $url = $queue;
            else {
                $name = \HH\Lib\Str\ends_with($queue, '.fifo')
                    ? \HH\Lib\Str\strip_suffix($queue, '.fifo').$suffix.'.fifo'
                    : $queue.$suffix;
                $url = $base === ''
                    ? $name
                    : \HH\Lib\Str\trim_right($base, '/').'/'.$name;
            }
        }
        if (($config['key'] ?? '') !== '') {
            $http = new Hacklar\CurlClient(
                shape(
                    'origin' => $endpoint,
                    'region' => $region,
                    'service' => 'sqs',
                    'access_key' => ($config['key'] ?? null) as string,
                    'secret' => ($config['secret'] ?? null) as string,
                    'token' => ($config['token'] ?? '') as string,
                ),
                30,
            );
        }
        $socket = $lane === 'default' &&
            !$shortPoll &&
            ($agent['enabled'] ?? false) === true
            ? (($agent['socket'] ?? '/tmp/cloud-agent.sock') as string)
            : null;
        $cloud = new Hacklar\CloudQueue(
            $queue,
            setting('LARAVEL_CLOUD_LOG_SOCKET', 'unix:///tmp/cloud-init.sock'),
            $socket is null ? null : new Hacklar\CurlClient(null, 65, $socket),
        );
    }
    $overflow = null;
    if (
        ($over['enabled'] ?? false) === true ||
        setting($prefix.'ENABLED', '0') === '1'
    ) {
        $store = ($over['store'] ?? setting($prefix.'STORE', 'database'))
            as string;
        if ($store === '') $store = 'database';
        invariant(
            $store === 'redis' || $store === 'database',
            'Invalid SQS overflow store',
        );
        $overflow = new \Illuminate\Cache\Repository(
            $store === 'redis'
                ? new \Illuminate\Cache\RedisStore(
                    new \Illuminate\Redis\RedisManager(redis()),
                    'lara_sqs_payloads:',
                )
                : new \Illuminate\Cache\DatabaseStore($db, 'lara_sqs_payloads'),
        );
    }
    return new \Illuminate\Queue\SqsQueue(
        $db,
        $http,
        $endpoint,
        $url,
        (int)setting('SQS_VISIBILITY_TIMEOUT', '60'),
        setting('SQS_MESSAGE_GROUP', 'default'),
        $overflow,
        $cloud,
        $overflow is nonnull &&
            (
                ($over['always'] ?? false) === true ||
                setting($prefix.'ALWAYS', '0') === '1'
            ),
        $shortPoll,
    );
}

function workflowEvents(
    Hacklar\Packages $packages,
    \Illuminate\Log\Logger $log,
): \Laravel\Workflow\WorkflowEvents {
    $events = new \Laravel\Workflow\WorkflowEvents($log);
    $packages->workflowEvents($events);
    return $events;
}

function jobs(
    \Illuminate\Database\Connection $db,
    ?string $lane = null,
    ?string $connection = null,
    bool $shortPoll = false,
    ?\Hacklar\QueueConnections $connections = null,
    ?\Laravel\Workflow\WorkflowEvents $workflowEvents = null,
    ?(function(): \Illuminate\Contracts\Mail\Factory) $mail = null,
    ?WorkflowStoreSelection $workflow = null,
    ?\Illuminate\Notifications\ChannelManager $notificationDelivery = null,
): Hacklar\JobQueue {
    $broadcastServices = new \Illuminate\Container\Container();
    $broadcastServices->instance<\Illuminate\Contracts\Broadcasting\Factory>(
        broadcasting($db),
    );
    $events =
        new \Illuminate\Events\Dispatcher<Announcement>($broadcastServices);
    $log = logger();
    $packages = packages();
    $registry = $connections ?? $workflow['connections'] ?? queueConnections();
    $queue = $registry
        ->open($db, $connection, $lane, $log, $shortPoll)
        ->withWorkflowEvents(
            $workflowEvents ?? workflowEvents($packages, $log),
        );
    \Illuminate\Broadcasting\BroadcastEvent::register(
        $queue,
        () ==> broadcasting($db),
    );
    if ($workflow is nonnull) {
        $driver = $workflow['driver'] ?? null;
        $stateDb = $workflow['database'] ?? null;
        invariant(
            ($driver is null) !== ($stateDb is null),
            'Expected one workflow store',
        );
        if ($driver is nonnull)
            $queue->withWorkflowDriver($driver, $workflow['name']);
        else $queue->withWorkflowStore($stateDb as nonnull, $workflow['name']);
    }
    $packages->jobs($queue, $db);
    $channels = new \HH\Lib\Ref($notificationDelivery);
    \Illuminate\Notifications\SendQueuedNotifications::register(
        $queue,
        () ==> {
            $manager = $channels->value ??
                notifications(\Illuminate\Container\Container::getInstance());
            $channels->value = $manager;
            return $manager;
        },
    );
    \Illuminate\Mail\SendQueuedMailable::register(
        $queue,
        $mail ?? mailFactory<>,
    );
    $queue->register('announce', async $message ==> {
        await cache($db)->put('last-announcement', $message, 3600);
        await $events->dispatch(new Announcement($message));
    });
    $queue->workflowResult(
        'approval',
        ($flow, $payload) ==> approvalWorkflow($flow, $db, $payload, null),
    );
    $queue->workflowResult('approval.token', ($flow, $payload) ==> {
        list($message, $token) = \json_decode(
            $payload,
            true,
            512,
            \JSON_FB_HACK_ARRAYS,
        ) as (string, string);
        return approvalWorkflow($flow, $db, $message, $token);
    });
    return $queue;
}

async function approvalWorkflow(
    \Laravel\Workflow\Workflow $flow,
    \Illuminate\Database\Connection $db,
    string $message,
    ?string $token,
): Awaitable<string> {
    $key = 'approval:'.$flow->id;
    $cacheKey =
        await approvalCacheStep($flow, $db, 'record', $key, $message, $key);
    await $flow->sleep('review-delay', 1);
    $decision = await (
        $token is null
            ? $flow->waitFor('decision')
            : $flow->waitForToken($token)
    );
    await approvalCacheStep(
        $flow,
        $db,
        'finish',
        $cacheKey,
        $decision,
        'finished',
    );
    return $decision;
}

function approvalCacheStep(
    \Laravel\Workflow\Workflow $flow,
    \Illuminate\Database\Connection $db,
    string $step,
    string $key,
    string $value,
    string $result,
): Awaitable<string> {
    $write = async (Hacklar\Executor $scope) ==> {
        await (
            new \Illuminate\Cache\Repository(
                new \Illuminate\Cache\DatabaseStore($scope, 'cache'),
            )
        )->put($key, $value, 86400);
        return $result;
    };
    // Reapplying the same write to this run's key is safe after a retry.
    return $flow->supportsTransactionalSteps()
        ? $flow->step($step, $write)
        : $flow->externalStep($step, $_ ==> $write($db));
}
