namespace Hacklar\Test;

use namespace Hacklar;
use type Facebook\XHP\HTML\{body, head, html};

<<__EntryPoint>>
async function feature_client_tests(): Awaitable<void> {
    $client = await \Hacklar\Test\Support\FeatureTest::create(
        \App\migrations(),
        $db ==> \App\application($db),
    );
    try {
        // The broker's reset link and the queued mail are signed and
        // sealed with the application key.
        \putenv('APP_KEY=base64:'.\base64_encode(\HH\Lib\Str\repeat('k', 32)));
        $client->fakeMailer();
        $email = 'test@example.test';
        await Hacklar\Writes::insert(
            $client->db,
            'lara_accounts',
            vec[dict[
                'email' => $email,
                'password' => \Hacklar\Hashing::configured()
                    ->make('fixture account password'),
                'email_verified_at' => '2026-01-01 00:00:00',
            ]],
        );
        $requested = await $client->json(
            'POST',
            '/forgot-password',
            dict['email' => $email],
            dict['X-Lara-Login' => '1'],
        );
        invariant($requested->status() === 202, 'Reset link requested');
        await $client->assertDatabaseHas(
            'password_reset_tokens',
            dict['email' => $email],
        );
        await $client->loginAs(new Hacklar\BrowserAuth($client->db), $email);
        $fakeQueue = $client->fakeQueue(keyset['mail.send'], keyset[]);
        $sent = await $client->json(
            'POST',
            '/account/email',
            dict[
                'email' => 'next@example.test',
                'current_password' => 'fixture account password',
            ],
        );
        $fakeQueue->assertPushed('mail.send', 1);
        $stored = await $client->db
            ->execute(Hacklar\Sql::raw('SELECT id FROM lara_jobs'));
        invariant(
            $sent->status() === 202 && $stored['rows'] === vec[],
            'HTTP client can observe the app queue without dispatching to a worker',
        );
        invariant(
            (await $client->json('POST', '/logout'))->status() === 204,
            'Account signed out',
        );
        $live = shape(
            'listeners' => vec[shape(
                'channel' => shape(
                    'type' => \Laravel\Inertia\LiveChannelType::PRIVATE,
                    'name' => 'orders.42',
                ),
                'events' => vec['OrderUpdated'],
            )],
            'throttle' => 750,
        );
        $props = dict[
            'lazy' => new \Laravel\Inertia\InertiaProp(async () ==> 'loaded'),
            'order' => new \Laravel\Inertia\InertiaProp(
                async () ==> 42,
                shape(
                    'load' => \Laravel\Inertia\PropLoad::DEFERRED,
                    'live' => $live,
                ),
            ),
            'report' => new \Laravel\Inertia\InertiaProp(
                async () ==> vec[1],
                shape(
                    'load' => \Laravel\Inertia\PropLoad::DEFERRED,
                    'group' => 'reports',
                    'merge' => \Laravel\Inertia\PropMerge::APPEND,
                ),
            ),
            'more' => new \Laravel\Inertia\InertiaProp(
                async () ==> 'optional',
                shape('load' => \Laravel\Inertia\PropLoad::OPTIONAL),
            ),
            'version' => new \Laravel\Inertia\InertiaProp(
                async () ==> 1,
                shape('once' => 'version'),
            ),
            'required' => new \Laravel\Inertia\InertiaProp(
                async () ==> 42,
                shape('load' => \Laravel\Inertia\PropLoad::ALWAYS),
            ),
            'items' => new \Laravel\Inertia\InertiaProp(
                async () ==> shape('data' => vec[]),
                shape(
                    'scroll' => $_ ==> shape(
                        'pageName' => 'p',
                        'currentPage' => 1,
                        'previousPage' => null,
                        'nextPage' => 2,
                    ),
                ),
            ),
        ];
        $r = new \Illuminate\Http\Request(
            'GET',
            '/app',
            '',
            dict[
                'x-inertia' => 'true',
                'x-inertia-except-once-props' => 'version',
            ],
        );
        list($initial, $meta) =
            await \Laravel\Inertia\InertiaProps::resolve($r, 'List', $props);
        invariant(
            !\HH\Lib\C\contains_key($initial, 'version') &&
                !\HH\Lib\C\contains_key($initial, 'more') &&
                ($meta['deferredProps'] ?? null) ===
                    dict[
                        'default' => vec['order'],
                        'reports' => vec['report'],
                    ] &&
                ($meta['liveProps'] ?? null) === dict['order' => $live] &&
                ($meta['mergeProps'] ?? null) === vec['items.data'],
            'Initial Inertia metadata',
        );
        $r->headers['x-inertia-partial-component'] = 'List';
        $r->headers['x-inertia-partial-data'] = 'report, more';
        list($partial, $partialMeta) =
            await \Laravel\Inertia\InertiaProps::resolve($r, 'List', $props);
        invariant(
            $partial ===
                dict[
                    'report' => vec[1],
                    'more' => 'optional',
                    'required' => 42,
                ] &&
                ($partialMeta['mergeProps'] ?? null) === vec['report'],
            'Deferred group loaded on partial visit',
        );
        $r->headers['x-inertia-partial-data'] = 'auth.user';
        list(
            $nested,
            $_nestedMetadata,
        ) = await \Laravel\Inertia\InertiaProps::resolve(
            $r,
            'List',
            dict[
                'auth' => dict[
                    'user' => 'Ada',
                    'private' => new \Laravel\Inertia\InertiaProp(async () ==> {
                        invariant_violation('Unselected nested prop is lazy');
                    }),
                ],
                'auth.abilities' => vec['read'],
            ],
        );
        invariant(
            $nested === dict['auth' => dict['user' => 'Ada']],
            'Nested partial reload resolves only requested descendants',
        );
        $r->headers['x-inertia-partial-data'] = 'auth';
        $r->headers['x-inertia-partial-except'] = 'auth.private';
        list($extended, $_extendedMetadata) =
            await \Laravel\Inertia\InertiaProps::resolve(
                $r,
                'List',
                dict[
                    'auth' => new \Laravel\Inertia\InertiaProp(
                        async () ==> dict['user' => 'Ada'],
                    ),
                    'auth.abilities' => vec['read'],
                ],
            );
        invariant(
            $extended ===
                dict[
                    'auth' => dict['user' => 'Ada', 'abilities' => vec['read']],
                ],
            'Dotted keys extend a lazy parent',
        );
        $inertia = new \Laravel\Inertia\Inertia(
            __DIR__,
            true,
            new Hacklar\Testing\FakeHttpClient(
                $_ ==> shape('status' => 503, 'body' => ''),
            ),
            '/render',
            dict['site' => 'Hacklar'],
            shape(
                'share' => async (\Illuminate\Http\Request $request) ==>
                    dict['lang' => $request->query['lang'] ?? 'en'],
                'version' => $_ ==> '2026-12',
                'asset_entries' =>
                    vec['resources/js/app.tsx', 'resources/css/site.css'],
                'asset_nonce' => $_ ==> 'inertia-fixture-nonce',
                'root' => (\Laravel\Inertia\InertiaRoot $parts) ==>
                    <html>
                        <head>{$parts['head']}{$parts['assets']}</head>
                        <body class="custom">{$parts['body']}</body>
                    </html>,
                'encrypt_history' => true,
            ),
        );
        $browser = new \Illuminate\Http\Request(
            'GET',
            '/app',
            '',
            dict[],
            dict[],
            dict['lang' => 'fr'],
        );
        $browser->session = await \Illuminate\Session\Store::open(
            new \Illuminate\Session\DatabaseSessionHandler($client->db),
            $browser,
        );
        \Laravel\Inertia\Inertia::flash($browser, 'notice', 'Queued');
        \Laravel\Inertia\Inertia::preserveFragment($browser);
        \Laravel\Inertia\Inertia::clearHistory($browser);
        $browser->rawQuery =
            'lang=fr&item%5B%5D=one&item%5B%5D=two&space=a%20b';
        $browser->headers['x-inertia'] = 'true';
        $browser->headers['x-inertia-version'] = 'old';
        $stale = await $inertia->page($browser, 'List', dict[]);
        invariant(
            $stale->status === 409 &&
                ($stale->headers['X-Inertia-Location'] ?? '') ===
                    '/app?'.$browser->rawQuery,
            'Version change retains original query string',
        );
        $browser->headers['x-inertia-version'] = '2026-12';
        $reply = await $inertia->page($browser, 'List', dict[]);
        $page = (
            (new \Illuminate\Testing\TestResponse($reply))->json() as dict<_, _>
        );
        invariant(
            ($page['clearHistory'] ?? false) === true &&
                ($page['encryptHistory'] ?? false) === true &&
                ($page['preserveFragment'] ?? false) === true &&
                ($page['flash'] ?? null) === dict['notice' => 'Queued'] &&
                ($page['sharedProps'] ?? null) === vec['site', 'lang'] &&
                ((($page['props'] ?? null) as dict<_, _>)['lang'] ?? null) ===
                    'fr',
            'Inertia history options, flash, and request sharing',
        );
        $reply = await $inertia->page(
            $browser,
            'List',
            dict[],
            200,
            null,
            shape('encrypt_history' => false),
        );
        $page = (
            (new \Illuminate\Testing\TestResponse($reply))->json() as dict<_, _>
        );
        invariant(
            ($page['clearHistory'] ?? true) === false &&
                ($page['encryptHistory'] ?? true) === false &&
                ($page['preserveFragment'] ?? true) === false &&
                ($page['flash'] ?? null) === dict[],
            'Once-only page flags and per-page history setting',
        );
        $large = await $inertia->page(
            $browser,
            'List',
            dict[
                'values' => vec[
                    9007199254740991,
                    -9007199254740992,
                    9223372036854775807,
                ],
            ],
            200,
            null,
            shape('preserve_big_integers' => true),
        );
        $largePage = (
            (new \Illuminate\Testing\TestResponse($large))->json() as dict<_, _>
        );
        $largeProps = ($largePage['props'] ?? null) as dict<_, _>;
        invariant(
            ($largePage['preserveBigIntegers'] ?? false) === true &&
                ($largeProps['values'] ?? null) ===
                    vec[
                        9007199254740991,
                        dict['$bigint' => '-9007199254740992'],
                        dict['$bigint' => '9223372036854775807'],
                    ],
            'Big integers use the Inertia lossless encoding',
        );
        $redirect = await \Laravel\Inertia\Inertia::redirects(
            $browser,
            async $_ ==> new \Illuminate\Http\Response(
                'unused',
                302,
                dict['Location' => '/app#results'],
            ),
        );
        invariant(
            $redirect->status === 409 &&
                $redirect->body === '' &&
                ($redirect->headers['X-Inertia-Redirect'] ?? '') ===
                    '/app#results',
            'Fragment redirects are followed on the client',
        );
        unset($browser->headers['x-inertia']);
        $fallback =
            await $inertia->page($browser, 'List', dict['text' => '</script>']);
        invariant(
            $fallback->status === 200 &&
                \HH\Lib\Str\contains($fallback->body, 'class="custom"') &&
                \HH\Lib\Str\contains($fallback->body, '<div id="app"></div>') &&
                \HH\Lib\Str\contains(
                    $fallback->body,
                    '/resources/css/site.css',
                ) &&
                \HH\Lib\Str\contains(
                    $fallback->body,
                    'nonce="inertia-fixture-nonce"',
                ) &&
                \HH\Lib\Str\contains($fallback->body, '\u003C\/script\u003E'),
            'SSR failure renders client shell in custom root',
        );
        list(
            $ssrHead,
            $ssrBody,
        ) = \Laravel\Inertia\InertiaSsrMarkup::fromResponse(shape(
            'status' => 200,
            'body' =>
                '{"head":["<title>Server</title>"],"body":"<main>Server</main>"}',
        ));
        $renderedHead = await $ssrHead->toHTMLStringAsync();
        $renderedBody = await $ssrBody->toHTMLStringAsync();
        invariant(
            $renderedHead === '<title>Server</title>' &&
                $renderedBody === '<main>Server</main>',
            'SSR output is carried as trusted XHP fragments',
        );
        $negotiate = new \Illuminate\Http\Request(
            'GET',
            '/',
            '',
            dict[
                'accept' => 'text/*;q=0.9,text/html;q=0,application/json;q=0.7',
            ],
        );
        invariant(
            $negotiate->prefers(vec['text/html', 'application/json']) ===
                'application/json',
            'Exact exclusion beats a wildcard',
        );
        invariant(
            $negotiate->prefers(vec['text/plain', 'application/json']) ===
                'text/plain',
            'Media range quality',
        );
        $download = \Illuminate\Http\Response::file(
            __FILE__,
            'text/plain',
            'source code.txt',
        );
        invariant(
            \HH\Lib\Str\contains(
                $download->headers['Content-Disposition'] ?? '',
                'source%20code.txt',
            ),
            'Encoded download filename',
        );
        {
            await using ($fakeDisk = Hacklar\Testing\FakeDisk::create()) {
                await $fakeDisk->disk
                    ->writeStream(
                        'dir/file',
                        new \HH\Lib\IO\MemoryHandle('original'),
                    );
                try {
                    await $fakeDisk->disk->writeStream(
                        'dir/file',
                        new \HH\Lib\IO\MemoryHandle('too large'),
                        5,
                    );
                    invariant_violation('Expected a storage size limit');
                } catch (Hacklar\HttpError $failure) {
                    invariant(
                        $failure->status === 413,
                        'The invalid write is rejected',
                    );
                }
                await $fakeDisk->assertContents('dir/file', 'original');
                $mounted = new \Illuminate\Filesystem\FilesystemManager(
                    'images',
                    'https://site.example.test',
                );
                $underlying = $fakeDisk->disk;
                $mounted->add('images', $_ ==> $underlying, '/images');
                invariant(
                    await $mounted->publicUrl('dir/file') ===
                        'https://site.example.test/images/dir/file',
                    'Custom local mount has a named public URL',
                );
                $headResponse = await $mounted->publicResponse(
                    new \Illuminate\Http\Request('HEAD', '/images/dir/file'),
                );
                invariant(
                    $headResponse is nonnull &&
                        ($headResponse->headers['Content-Length'] ?? '') ===
                            '8',
                    'Custom mount HEAD is efficient',
                );
                await $fakeDisk->assertMissing('dir/absent');
            }
        }
        $rules = new \Illuminate\Validation\Validator(null, dict[
            'terms' => 'on',
            'status' => 'draft',
            'confirm' => 'draft',
            'score' => 8,
            'tags' => vec['a', 'b'],
            'calendar' => '2024-02-29',
            'lookup' => dict['en' => dict['name' => 'One']],
        ]);
        $rules->field(
            'terms',
            vec[\Illuminate\Validation\Validator::accepted()],
        );
        $rules->sometimes(
            'status',
            vec[
                \Illuminate\Validation\Validator::required(),
                \Illuminate\Validation\Validator::oneOf(
                    keyset['draft', 'published'],
                ),
            ],
            $data ==> ($data['terms'] ?? '') === 'on',
        );
        $rules->same('confirm', 'status');
        $rules->field(
            'score',
            vec[\Illuminate\Validation\Validator::number(0, 10)],
        );
        $rules->field(
            'tags',
            vec[
                \Illuminate\Validation\Validator::listOf(1, 4),
                \Illuminate\Validation\Validator::distinct(),
            ],
        );
        $rules->field(
            'tags.0',
            vec[\Illuminate\Validation\Validator::pattern(re'/^[a-z]$/D')],
        );
        $rules->field(
            'optional',
            vec[\Illuminate\Validation\Validator::nullable(
                \Illuminate\Validation\Validator::date(),
            )],
        );
        $rules->field(
            'calendar',
            vec[\Illuminate\Validation\Validator::date()],
        );
        $rules->field(
            'lookup.*.name',
            vec[\Illuminate\Validation\Validator::required()],
        );
        $rules->check();
        $invalid = new \Illuminate\Validation\Validator(
            null,
            dict['dates' => vec['2025-02-29'], 'tags' => vec['one', 'one']],
        );
        $invalid->field(
            'dates.*',
            vec[\Illuminate\Validation\Validator::date()],
        );
        $invalid->field(
            'tags',
            vec[\Illuminate\Validation\Validator::distinct()],
        );
        try {
            $invalid->check();
            invariant_violation('Expected invalid date and duplicate values');
        } catch (\Illuminate\Validation\ValidationException $invalidFields) {
            invariant(
                \HH\Lib\C\count($invalidFields->errors()) === 2 &&
                    \HH\Lib\C\contains_key($invalidFields->errors(), 'dates.0'),
                'Nested validation errors',
            );
        }
        $routing = \Illuminate\Foundation\Application::configure()->withRouting(
            ($router, $_services) ==> {
                $router->named(
                    Hacklar\Method::PATCH,
                    'items',
                    '/items/{key?}',
                    async $r ==> new \Illuminate\Http\Response(
                        $r->route()?->originalParameter('key') ?? 'all',
                        200,
                    ),
                );
                $router->whereRouteParameter(
                    'items',
                    'key',
                    $key ==> $key === 'allowed',
                );
                invariant(
                    $router->url('items', dict[]) === '/items',
                    'Optional URL segment',
                );
            },
        )
            ->create();
        $optional = await $routing->handle(
            new \Illuminate\Http\Request('PATCH', '/items'),
        );
        $bad = await $routing->handle(
            new \Illuminate\Http\Request('PATCH', '/items/unlisted'),
        );
        $missing = await $routing->handle(
            new \Illuminate\Http\Request('OPTIONS', '/items/unlisted'),
        );
        $options = await $routing->handle(
            new \Illuminate\Http\Request('OPTIONS', '/items/allowed'),
        );
        invariant(
            $missing->status === 404 &&
                ($options->headers['Allow'] ?? '') === 'PATCH',
            'Allowed methods respect route constraints',
        );
        $spoof = await $routing->handle(new \Illuminate\Http\Request(
            'POST',
            '/items/allowed',
            '',
            dict['content-type' => 'application/x-www-form-urlencoded'],
            dict[],
            dict[],
            '',
            dict['_method' => 'patch'],
        ));
        invariant(
            $optional->body === 'all' &&
                $bad->status === 404 &&
                $spoof->body === 'allowed',
            'Optional constrained route and override',
        );
        await catch_all_route_test();
        $factory = \App\Models\Users::factory()
            ->on($client->db)
            ->set('name', 'Test user');
        $fixture = await $factory->make();
        invariant(
            $fixture->count() === 1 &&
                $fixture->offsetGet(0)->id > 0 &&
                $fixture->offsetGet(0)->name === 'Test user' &&
                !$fixture->offsetGet(0)->exists,
            'Factory state',
        );
        $createdRows = await $client->db->transaction(
            $tx ==> $factory->count(2)
                ->on($tx)
                ->sequence(dict['id' => 20001], dict['id' => 20002])
                ->create(),
        );
        invariant(
            $createdRows->offsetGet(1)->id === 20002 &&
                $createdRows->offsetGet(1)->exists,
            'Factory persists typed models',
        );
        $ability = new Hacklar\Ability<string, int>(
            async ($user, $id) ==> {
                $model = await \App\Models\Users::find($id, $client->db);
                return
                    $model is nonnull && $user === $model->getAttribute(#name)
                        ? null
                        : new Hacklar\HttpError(404, 'Unknown profile');
            },
            async ($user, $_id) ==> $user === 'moderator' ? true : null,
        );
        invariant(
            await $ability->allows('moderator', 1989),
            'Administrator override',
        );
        invariant(await $ability->allows('Test user', 20001), 'Owner allowed');
        invariant(!(await $ability->allows(null, 20001)), 'Guest denied');
        try {
            await $ability->authorize('stranger', 20001);
            invariant_violation('Expected a policy denial');
        } catch (Hacklar\HttpError $denial) {
            invariant(
                $denial->status === 404 &&
                    $denial->getMessage() === 'Unknown profile',
                'Policy denial preserved',
            );
        }
        $console = \App\commands($client->db);
        invariant(
            await $console->run(vec['db:seed', '--force']) === 0,
            'Seed database',
        );
        invariant(
            await $console->run(vec['db:seed', 'users', '--force']) === 0,
            'Repeat named seeder',
        );
        await $client->assertDatabaseHas(
            'users',
            dict['id' => 10001, 'name' => 'Example 10001'],
        );
        $cors = \Illuminate\Foundation\Application::configure()->withCors(
            new \Illuminate\Http\Middleware\HandleCors(shape(
                'paths' => vec['*'],
                'allowed_origins' => vec['https://app.example'],
                'allowed_methods' => vec['GET'],
                'allowed_headers' => vec['X-Test'],
                'supports_credentials' => true,
            )),
        )
            ->create();
        $headers = dict[
            'origin' => 'https://app.example',
            'access-control-request-method' => 'GET',
            'access-control-request-headers' => 'X-TEST',
        ];
        $preflight = await $cors->handle(
            new \Illuminate\Http\Request('OPTIONS', '/', '', $headers),
        );
        invariant(
            $preflight->status === 204 &&
                (
                    $preflight->headers['Access-Control-Allow-Credentials'] ??
                    ''
                ) ===
                    'true',
            'Allowed preflight',
        );
        $headers['access-control-request-headers'] = 'Authorization';
        $blocked = await $cors->handle(
            new \Illuminate\Http\Request('OPTIONS', '/', '', $headers),
        );
        invariant(
            $blocked->status === 204 &&
                ($blocked->headers['Access-Control-Allow-Headers'] ?? '') ===
                    'x-test',
            'A preflight reports the allowed headers for the browser to enforce',
        );
        $missing = await $cors->handle(
            new \Illuminate\Http\Request('GET', '/', '', $headers),
        );
        invariant(
            $missing->status === 404 &&
                ($missing->headers['Access-Control-Allow-Origin'] ?? '') ===
                    'https://app.example',
            'Cross-origin error response',
        );
        $scoped = new \Illuminate\Http\Middleware\HandleCors(shape(
            'paths' => vec['api/*'],
            'paths_by_host' => dict['admin.example' => vec['/']],
            'allowed_origins' => vec['https://app.example'],
            'allowed_methods' => vec['GET'],
            'allowed_headers' => vec[],
        ));
        $ok = async ($_) ==> new \Illuminate\Http\Response('', 200);
        $origin = dict['origin' => 'https://app.example'];
        $api = await $scoped->handle(
            new \Illuminate\Http\Request('GET', '/api/users', '', $origin),
            $ok,
        );
        $web = await $scoped->handle(
            new \Illuminate\Http\Request('GET', '/home', '', $origin),
            $ok,
        );
        $admin = await $scoped->handle(
            new \Illuminate\Http\Request(
                'GET',
                '/',
                '',
                dict[
                    'origin' => 'https://app.example',
                    'host' => 'admin.example',
                ],
            ),
            $ok,
        );
        \Illuminate\Http\Middleware\HandleCors::skipWhen(
            $request ==> $request->is('api/internal'),
        );
        $skipped = await $scoped->handle(
            new \Illuminate\Http\Request('GET', '/api/internal', '', $origin),
            $ok,
        );
        \Illuminate\Http\Middleware\HandleCors::flushState();
        invariant(
            \HH\Lib\C\contains_key(
                $api->headers,
                'Access-Control-Allow-Origin',
            ) &&
                !\HH\Lib\C\contains_key($web->headers, 'Vary') &&
                \HH\Lib\C\contains_key(
                    $admin->headers,
                    'Access-Control-Allow-Origin',
                ) &&
                !\HH\Lib\C\contains_key($skipped->headers, 'Vary'),
            'CORS applies to configured paths, per host, unless skipped',
        );
        $router = new \Illuminate\Routing\Router();
        $router->group(
            shape(
                'prefix' => '/v1',
                'as' => 'v1.',
                'middleware' => vec[async (
                    \Illuminate\Http\Request $r,
                    \HackCompat\Handler $next,
                ) ==> {
                    $response = await $next($r);
                    $response->headers['X-Group'] = 'v1';
                    return $response;
                }],
            ),
            $routes ==> {
                $action = async (\Illuminate\Http\Request $r) ==>
                    new \Illuminate\Http\Response(
                        $r->route()?->originalParameter('id') ?? 'collection',
                        200,
                    );
                $routes->apiResource('people', '/people', shape(
                    'index' => $action,
                    'store' => $action,
                    'show' => $action,
                    'update' => $action,
                    'destroy' => $action,
                ));
            },
        );
        $url = $router->url('v1.people.update', dict['id' => 'user 2']);
        $patched = await $router->dispatch(
            new \Illuminate\Http\Request('PATCH', $url),
        );
        invariant(
            $url === '/v1/people/user%202' &&
                $patched->body === 'user 2' &&
                ($patched->headers['X-Group'] ?? '') === 'v1',
            'Resource group path, parameters and middleware',
        );
        $running = new \HH\Lib\Ref(0);
        $peak = new \HH\Lib\Ref(0);
        $task = async () ==> {
            $running->value++;
            $peak->value = \HH\Lib\Math\maxva($peak->value, $running->value);
            await \HH\Asio\usleep(1000);
            $running->value--;
            return 'done';
        };
        $results = await \Laravel\Task\Tasks::run(
            dict['a' => $task, 'b' => $task, 'c' => $task],
            2,
        );
        invariant(
            $results === dict['a' => 'done', 'b' => 'done', 'c' => 'done'] &&
                $peak->value === 2,
            'Bounded concurrent tasks',
        );
        $slow = async (\Laravel\Task\TaskContext $ctx) ==> {
            await $ctx->pause(30000);
            return 'late';
        };
        $first =
            await \Laravel\Task\Tasks::first(vec[$slow, async $_ ==> 'ready']);
        invariant($first === 'ready', 'First task returns early');
        invariant(
            await \Laravel\Task\Tasks::timeout(30000, async $_ ==> 'ready') ===
                'ready',
            'Early completion cancels the deadline',
        );
        try {
            await \Laravel\Task\Tasks::timeout(1, $slow);
            invariant_violation('Task did not time out');
        } catch (\Laravel\Task\TaskTimeout $_) {
        }
        $replica = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        try {
            $registry = new \Illuminate\Database\DatabaseManager();
            $registry->add('sticky', $client->db, $replica);
            $registry->add('replica', $client->db, $replica, false);
            $count = Hacklar\Sql::raw('SELECT COUNT(*) AS n FROM routing_test');
            foreach (vec[$client->db, $replica] as $connection) {
                await $connection->execute(
                    Hacklar\Sql::raw('CREATE TABLE routing_test (v INTEGER)'),
                );
            }
            $sticky = $registry->connection('sticky');
            $split = $registry->connection('replica');
            $insert = Hacklar\Sql::raw('INSERT INTO routing_test VALUES (1)');
            await $replica->execute($insert);
            invariant(
                (int)((await $sticky->select($count))['rows'][0]['n'] ?? -1) ===
                    1,
                'Initial read on replica',
            );
            await $sticky->execute($insert);
            await $sticky->execute($insert);
            invariant(
                (int)((await $sticky->select($count))['rows'][0]['n'] ?? -1) ===
                    2,
                'Sticky primary read',
            );
            await $split->transaction(async $tx ==> {
                invariant(
                    (int)(
                        (await $tx->execute($count))['rows'][0]['n'] ?? -1
                    ) ===
                        2,
                    'Transaction on primary',
                );
                await $tx->execute($insert);
            });
            invariant(
                (int)((await $split->select($count))['rows'][0]['n'] ?? -1) ===
                    1,
                'Nonsticky replica read',
            );
        } finally {
            await $replica->close();
        }
        $lock = new \Illuminate\Cache\DatabaseLock(
            $client->db,
            'cache_locks',
            'exclusive',
            30,
        );
        if (!await $lock->acquire()) $lock = null;
        invariant($lock is nonnull, 'Initial lock acquisition');
        invariant(
            !await (
                new \Illuminate\Cache\DatabaseLock(
                    $client->db,
                    'cache_locks',
                    'exclusive',
                    30,
                )
            )->acquire(),
            'Held lock blocks another owner',
        );
        await $client->db
            ->execute(
                Hacklar\Sql::raw('UPDATE cache_locks SET expiration = 0'),
            );
        $successor = new \Illuminate\Cache\DatabaseLock(
            $client->db,
            'cache_locks',
            'exclusive',
            30,
        );
        if (!await $successor->acquire()) $successor = null;
        invariant($successor is nonnull, 'New owner acquires expired lock');
        invariant(!await $lock->release(), 'Stale owner cannot release');
        invariant(await $successor->release(), 'Current owner releases');
        $flags = new \Laravel\Feature\FeatureFlags($client->db);
        await $flags->set('search', true);
        await $flags->set('search', false, 'guest');
        invariant(await $flags->enabled('search'), 'Default enabled');
        invariant(
            await $flags->enabled('search', 'editor'),
            'Scope inherits default',
        );
        invariant(!await $flags->enabled('search', 'guest'), 'Scope override');
        $cache = new \Illuminate\Cache\Repository(
            new \Illuminate\Cache\DatabaseStore($client->db, 'cache'),
        );
        await $cache->put('answer', '42', 60);
        invariant(await $cache->get('answer') === '42', 'Read cached value');
        await $cache->forget('answer');
        invariant(await $cache->get('answer') is null, 'Forget cached value');
        $fake = new Hacklar\Testing\FakeHttpClient(
            $_ ==> shape('status' => 200, 'body' => '{"id":"resend-1"}'),
        );
        $resend = new \Illuminate\Mail\MailManager(
            new \Illuminate\Container\Container(),
            shape(
                'default' => 'resend',
                'from' => shape('address' => 'sender@example.org'),
                'mailers' => dict[
                    'resend' => shape(
                        'transport' => 'resend',
                        'key' => 'test-key',
                        'client' => $fake,
                    ),
                ],
            ),
        );
        await $resend->mailer()->raw('Hello', $message ==> {
            $message->to('dest@example.org')->subject('Testing');
        });
        $sent = $fake->sent()[0];
        invariant(
            $sent['method'] === 'POST' &&
                $sent['url'] === 'https://api.resend.com/emails' &&
                ($sent['headers']['Authorization'] ?? null) ===
                    'Bearer test-key',
            'Mail transport',
        );
        $memory = new \Illuminate\Mail\Transport\ArrayTransport();
        $local = new \Illuminate\Mail\MailManager(
            new \Illuminate\Container\Container(),
            shape(
                'default' => 'memory',
                'from' => shape('address' => 'app@example.test'),
                'mailers' => dict['memory' => shape('transport' => 'memory')],
            ),
        );
        $local->extend('memory', ($_, $_) ==> $memory);
        $notifications = new \Illuminate\Notifications\ChannelManager(
            new \Illuminate\Container\Container(),
        );
        $notifications->extend(
            'custom',
            $_ ==> new \Illuminate\Notifications\Channels\MailChannel($local),
        );
        await $notifications->sendNow(
            (new \Illuminate\Notifications\AnonymousNotifiable())
                ->route('mail', 'reader@example.test'),
            new \App\TextNotification(vec['custom'], 'Test', 'Hi'),
        );
        $captured = $memory->messages()->first()?->getOriginalMessage();
        invariant(
            ($captured?->getTo() ?? vec[])[0]->getAddress() ===
                'reader@example.test' &&
                \HH\Lib\Str\contains($captured?->getTextBody() ?? '', 'Hi') &&
                $captured?->getSubject() === 'Test',
            'Custom notification channel captured',
        );
        $broken = new Hacklar\Testing\FakeHttpClient(
            $_ ==> shape('status' => 503, 'body' => '{}'),
        );
        $sesHttp = new Hacklar\Testing\FakeHttpClient(
            $_ ==> shape('status' => 200, 'body' => '{}'),
        );
        $fallback = new \Illuminate\Mail\MailManager(
            new \Illuminate\Container\Container(),
            shape(
                'default' => 'failover',
                'from' => shape('address' => 'from@example.test'),
                'mailers' => dict[
                    'failover' => shape(
                        'transport' => 'failover',
                        'mailers' => vec['resend', 'ses'],
                    ),
                    'resend' => shape(
                        'transport' => 'resend',
                        'key' => 'key',
                        'client' => $broken,
                    ),
                    'ses' => shape(
                        'transport' => 'ses-v2',
                        'endpoint' => 'https://ses.example.test',
                        'client' => $sesHttp,
                    ),
                ],
            ),
        );
        await $fallback->mailer()->send(
            shape(
                'html' => async (dict<string, mixed> $data) ==> {
                    $message = $data['message'] ?? null;
                    invariant(
                        $message is \Illuminate\Mail\Message,
                        'The view data carries the message',
                    );
                    return '<p>HTML <img src="'.
                        $message->embedData("\0\xff", 'sample.bin').
                        '"></p>';
                },
                'text' => async $_ ==> 'Text',
            ),
            dict[],
            $message ==> {
                $message->to('reader@example.test')->subject('A test');
            },
        );
        $sentMail = $sesHttp->sent()[0];
        $sesBody = mail_json_body($sentMail['body'] ?? '');
        $content = $sesBody['Content'] ?? null;
        $rawContent = $content is dict<_, _> ? ($content['Raw'] ?? null) : null;
        $data = $rawContent is dict<_, _> ? ($rawContent['Data'] ?? '') : '';
        $raw = \base64_decode($data as string) as string;
        invariant(
            $sentMail['url'] ===
                'https://ses.example.test/v2/email/outbound-emails' &&
                \HH\Lib\Str\contains($raw, 'AP8=') &&
                \HH\Lib\Str\contains($raw, 'Content-Disposition: inline'),
            'SES failover preserves binary inline attachment',
        );
        $attempt = new \HH\Lib\Ref(0);
        $wire = new Hacklar\Testing\FakeHttpClient($_ ==> {
            $attempt->value++;
            return shape(
                'status' => $attempt->value === 1 ? 503 : 200,
                'body' => '',
            );
        });
        $pending = (
            new \Illuminate\Http\Client\PendingRequest(
                $wire,
                'https://remote.example/v1',
            )
        )
            ->withToken('token')
            ->retry(2, 0);
        $got = await $pending->get('/find', dict['q' => 'a b']);
        invariant(
            $got->status() === 200 &&
                $wire->sent()[1]['url'] ===
                    'https://remote.example/v1/find?q=a%20b',
            'Repeat eligible request',
        );
        $jsonReply =
            await $pending->json('POST', '/events', dict['ready' => true]);
        $formReply = await $pending->form('/login', dict['name' => 'a+b']);
        $multipartReply = await $pending->multipart('/upload', vec[shape(
            'name' => 'document',
            'contents' => "\0file",
            'filename' => 'x.bin',
            'type' => 'application/octet-stream',
        )]);
        invariant(
            $formReply->status() === 200 &&
                $jsonReply->status() === 200 &&
                $multipartReply->status() === 200 &&
                \HH\Lib\Str\contains(
                    $wire->sent()[4]['body'] ?? '',
                    "\0file",
                ) &&
                $wire->sent()[3]['body'] === 'name=a%2Bb',
            'Encoded form and binary multipart',
        );
        $delivery = new Hacklar\Testing\FakeHttpClient(
            $_ ==> shape('status' => 200, 'body' => '{"ok":true}'),
        );
        $slack = new \Laravel\Slack\Bot(
            $delivery,
            shape('bot_token' => 'test'),
            new Hacklar\Clock(),
        );
        await (new \Laravel\Slack\SlackChannel($slack))->sendText(
            'C1',
            'Ready',
            'Review <posted>',
        );
        await $slack->post(
            \Laravel\Slack\Route::channel('C1'),
            (new \Laravel\Slack\Message(\Laravel\Slack\md('Review')))
                ->withBlocks(new \Laravel\Slack\Header('Review'))
                ->inThread('123.45'),
        );
        invariant(
            ($delivery->sent()[0]['body'] ?? '') ===
                '{"channel":"C1","text":"*Ready*\nReview &lt;posted&gt;"}' &&
                \HH\Lib\Str\contains(
                    $delivery->sent()[1]['body'] ?? '',
                    '"thread_ts":"123.45"',
                ),
            'Threaded Slack blocks',
        );
        await (new \App\SmsChannel($delivery, 'test', '+15555550100'))->send(
            (new \Illuminate\Notifications\AnonymousNotifiable())
                ->route('sms', '+15555550101'),
            new \App\TextNotification(vec['sms'], 'Ready', 'Review posted'),
        );
        invariant(
            $delivery->sent()[2]['url'] ===
                'https://api.telnyx.com/v2/messages',
            'SMS endpoint',
        );
        await $client->loginAs(new Hacklar\BrowserAuth($client->db), 'admin');
        $profile = await $client->json('GET', '/profiles/admin');
        invariant($profile->status() === 200, 'Authenticated profile');
        $created = await $client->json(
            'POST',
            '/users',
            dict['id' => 1, 'name' => 'Ada', 'email' => 'ada@example.org'],
        );
        invariant(
            $created->status() === 201,
            'Create user on isolated database',
        );
        await $client->assertDatabaseHas(
            'users',
            dict['id' => 1, 'name' => 'Ada'],
        );
        $logout = await $client->json('POST', '/logout');
        invariant($logout->status() === 204, 'Authenticated CSRF token');
        $guest = await $client->json('GET', '/me');
        invariant($guest->status() === 401, 'Logged out');
    } finally {
        await $client->close();
    }
}

async function catch_all_route_test(): Awaitable<void> {
    $app = \Illuminate\Foundation\Application::configure()->withRouting((
        $routes,
        $_services,
    ) ==> {
        $routes->get(
            '/build/chunks/fixed.js',
            async $_ ==> new \Illuminate\Http\Response('exact', 200),
        );
        $routes->named(
            Hacklar\Method::GET,
            'asset',
            '/build/{asset...}',
            async $r ==> new \Illuminate\Http\Response(
                $r->route()?->originalParameter('asset') ?? '',
                200,
            ),
        );
        $routes->whereRouteParameter(
            'asset',
            'asset',
            $asset ==> \HH\Lib\Str\ends_with($asset, '.js'),
        );
        invariant(
            $routes->url(
                'asset',
                dict['asset' => 'chunks/part one/view%.js'],
            ) ===
                '/build/chunks/part%20one/view%25.js',
            'A catch-all named URL encodes its components separately',
        );
        foreach (
            vec[
                dict[],
                dict['asset' => 'chunks//view.js'],
                dict['asset' => '../view.js'],
            ] as $params
        ) {
            $rejected = false;
            try {
                $routes->url('asset', $params);
            } catch (\HH\InvariantException $_) {
                $rejected = true;
            }
            invariant($rejected, 'A catch-all URL requires valid components');
        }
        $rejected = false;
        try {
            $routes->get(
                '/bad/{asset...}/later',
                async $_ ==> new \Illuminate\Http\Response('', 200),
            );
        } catch (\HH\InvariantException $_) {
            $rejected = true;
        }
        invariant($rejected, 'A catch-all route must be terminal');
    })
        ->create();
    $path = '/build/chunks/part%20one/view%25.js';
    $nested = await $app->handle(new \Illuminate\Http\Request('GET', $path));
    $single = await $app->handle(
        new \Illuminate\Http\Request('GET', '/build/index.js'),
    );
    $exact = await $app->handle(
        new \Illuminate\Http\Request('GET', '/build/chunks/fixed.js'),
    );
    invariant(
        $nested->body === 'chunks/part one/view%.js' &&
            $single->body === 'index.js' &&
            $exact->body === 'exact',
        'Catch-all captures the suffix and earlier exact routes retain priority',
    );
    $blocked = await $app->handle(
        new \Illuminate\Http\Request('OPTIONS', '/build/chunks/view.css'),
    );
    invariant(
        $blocked->status === 404,
        'Catch-all constraints see the whole path',
    );
    $options =
        await $app->handle(new \Illuminate\Http\Request('OPTIONS', $path));
    invariant(
        $options->status === 200 &&
            ($options->headers['Allow'] ?? '') === 'GET,HEAD',
        'A valid catch-all participates in method matching',
    );
    foreach (
        vec[
            '/build',
            '/build/',
            '/build/chunks//view.js',
            '/build/chunks/%2e%2e/view.js',
            '/build/chunks%2Fview.js',
            '/build/chunks%5Cview.js',
            '/build/chunks/%00view.js',
        ] as $invalid
    ) {
        $response =
            await $app->handle(new \Illuminate\Http\Request('GET', $invalid));
        invariant(
            $response->status === 404,
            'Rejected malformed path %s',
            $invalid,
        );
    }
}
