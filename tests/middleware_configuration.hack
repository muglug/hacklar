namespace Hacklar\Test;

use namespace HH\Lib\Vec;
use type Illuminate\Foundation\Application;
use type Hacklar\MiddlewareReference;
use type Illuminate\Foundation\Configuration\Middleware;
use type Illuminate\Http\{Request, Response};

<<__EntryPoint>>
async function middleware_configuration_test(): Awaitable<void> {
    await global_middleware_edits_contract();
    await explicit_global_middleware_contract();
    http_kernel_middleware_accessors();
    await input_transform_middleware_contract();
    await trust_hosts_contract();
    echo "Global middleware configuration OK\n";
}

async function global_middleware_edits_contract(): Awaitable<void> {
    $original = trace_middleware('original');
    $removed = trace_middleware('removed');
    $last = trace_middleware('last');
    $first = trace_middleware('first');
    $second = trace_middleware('second');
    $replacement = trace_middleware('replacement');
    $repeat = trace_middleware('repeat');
    $otherRepeat = trace_middleware('repeat');
    $unusedRepeat = trace_middleware('repeat');

    $app = Application::configure()
        ->withRouting(($router, $_services) ==> {
            $router->named(
                \Hacklar\Method::GET,
                'middleware.configured',
                '/pipeline',
                async $_request ==> new Response('handler', 200),
                vec[trace_middleware('route')],
            );
        })
        ->withMiddleware($original)
        ->withMiddleware($removed)
        ->withMiddleware($last)
        ->withMiddlewareConfiguration(($middleware) ==> {
            $stack = $middleware
                ->prepend(vec[$second, $removed])
                ->prepend($first)
                ->append($repeat)
                ->append(vec[$otherRepeat, $first, $repeat, $removed])
                ->remove(vec[$removed, $unusedRepeat])
                ->replace($original, trace_middleware('superseded'))
                ->replace(
                    $original,
                    vec[$replacement, trace_middleware('extra')],
                )
                ->insertBefore($original, trace_middleware('before'))
                ->insertAfter($original, trace_middleware('after'))
                ->replace($replacement, trace_middleware('recursive'))
                ->getGlobalMiddleware();

            invariant(
                \HH\Lib\C\count($stack) === 9,
                'The same callable is selected once, independently wrapped callables remain distinct',
            );
        })
        ->withMiddlewareConfiguration(($middleware) ==> {
            $stack = $middleware
                ->insertBefore($last, trace_middleware('second-config'))
                ->getGlobalMiddleware();
            invariant(
                \HH\Lib\C\count($stack) === 10,
                'A subsequent registrar edits the active stack',
            );
        })
        ->withMiddleware(trace_middleware('legacy-tail'))
        ->create();

    $response = await $app->handle(new Request('GET', '/pipeline'));
    invariant(
        $response->status === 200 &&
            $response->body ===
                'first(second(before(replacement(extra(after(second-config(last(repeat(repeat(legacy-tail(route(handler))))))))))))',
        'The configured global middleware wraps the original route dispatch in stack order',
    );
}

async function explicit_global_middleware_contract(): Awaitable<void> {
    $base = trace_middleware('base');
    $explicit = trace_middleware('explicit');

    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->get(
            '/pipeline',
            async $_request ==> new Response('handler', 200),
        );
    })
        ->withMiddleware($base)
        ->withMiddlewareConfiguration(
            ($middleware) ==> {
                $stack = $middleware->use(vec[$explicit, $explicit])
                    ->getGlobalMiddleware();
                invariant(
                    $stack === vec[$explicit],
                    'An explicit stack overrides the registered default stack',
                );
            },
        )
        ->create();
    $response = await $app->handle(new Request('GET', '/pipeline'));
    invariant(
        $response->body === 'explicit(handler)',
        'The explicit stack reaches dispatch',
    );

    $config = new Middleware(vec[$base]);
    invariant(
        $config->use(vec[])->getGlobalMiddleware() === vec[$base],
        'An empty explicit stack falls back to the configured defaults',
    );

    $auth = MiddlewareReference::alias('auth');
    $csrf = MiddlewareReference::alias('csrf');
    $throttle = MiddlewareReference::alias('throttle');
    $session = MiddlewareReference::alias('session');
    $bindings = MiddlewareReference::alias('bindings');
    $groups = (new Middleware())
        ->appendToGroup('web', $auth)
        ->group('web', vec[$session, $csrf])
        ->prependToGroup('web', vec[MiddlewareReference::alias('session')])
        ->insertBeforeInGroup('web', $csrf, $throttle)
        ->insertAfterInGroup('web', $csrf, $bindings)
        ->replaceInGroup('web', $bindings, MiddlewareReference::alias('sub'))
        ->removeFromGroup('web', MiddlewareReference::alias('throttle'))
        ->web(
            vec[],
            vec[MiddlewareReference::alias('first')],
            vec[MiddlewareReference::alias('missing')],
            vec[tuple(
                MiddlewareReference::alias('absent'),
                MiddlewareReference::alias('never'),
            )],
        )
        ->api(
            vec[$throttle],
            vec[],
            vec[$auth],
            vec[tuple($throttle, MiddlewareReference::alias('limited'))],
        )
        ->getMiddlewareGroups();
    $names = (vec<\Illuminate\Routing\RouteMiddleware> $entries) ==> Vec\map(
        $entries,
        $entry ==> $entry is MiddlewareReference ? $entry->name() : '?',
    );
    invariant(
        $names($groups['web'] ?? vec[]) ===
            vec['first', 'session', 'csrf', 'sub', 'auth'] &&
            $names($groups['api'] ?? vec[]) === vec['limited'],
        'Group edits apply in order, deduplicate, and reach groups defined later',
    );

    $legacy = Application::configure()->withRouting(($router, $_services) ==> {
        $router->get(
            '/pipeline',
            async $_request ==> new Response('handler', 200),
        );
    })
        ->withMiddleware($base)
        ->withMiddleware($base)
        ->create();
    $response = await $legacy->handle(new Request('GET', '/pipeline'));
    invariant(
        $response->body === 'base(base(handler))',
        'Direct legacy registration can still run the same callable twice',
    );
}

function http_kernel_middleware_accessors(): void {
    $app = new Application();
    $kernel = new \Illuminate\Foundation\Http\Kernel($app);
    $first = trace_middleware('first');
    $second = trace_middleware('second');
    $auth = MiddlewareReference::alias('auth');
    $csrf = MiddlewareReference::alias('csrf');
    $chained = $kernel->pushMiddleware($first)
        ->pushMiddleware($first)
        ->prependMiddleware($second)
        ->setMiddlewareGroups(dict['web' => vec[$csrf]])
        ->appendMiddlewareToGroup('web', $auth)
        ->prependMiddlewareToGroup('web', $auth)
        ->setMiddlewareAliases(dict['first' => $first])
        ->setMiddlewarePriority(vec[$csrf])
        ->prependToMiddlewarePriority($auth)
        ->appendToMiddlewarePriority($auth)
        ->addToMiddlewarePriorityAfter(vec[$csrf], $auth)
        ->addToMiddlewarePriorityBefore(vec[$csrf], $auth)
        ->hasMiddleware($first);
    $missing = false;
    try {
        $kernel->appendMiddlewareToGroup('api', $auth);
    } catch (\InvalidArgumentException $_) {
        $missing = true;
    }
    $global = $kernel->getGlobalMiddleware();
    invariant(
        \HH\Lib\C\count($global) === 2 &&
            $global[0] === $second &&
            $global[1] === $first &&
            $kernel->hasMiddleware($first) &&
            ($kernel->getMiddlewareGroups()['web'] ?? vec[]) ===
                vec[$csrf, $auth] &&
            $kernel->getMiddlewareAliases() === dict['first' => $first] &&
            $kernel->getRouteMiddleware() === dict['first' => $first] &&
            $kernel->getMiddlewarePriority() === vec[$auth, $csrf] &&
            $missing &&
            $chained,
        'The HTTP kernel edits the application and router middleware',
    );
    invariant(
        !$kernel->setGlobalMiddleware(vec[])->hasMiddleware($first),
        'The global stack can be reset',
    );
}

function trace_middleware(string $label): \HackCompat\Middleware {
    return async (Request $request, \HackCompat\Handler $next) ==> {
        $response = await $next($request);
        $response->body = $label.'('.$response->body.')';
        return $response;
    };
}

async function input_transform_middleware_contract(): Awaitable<void> {
    $seen = new \HH\Lib\Ref<dict<arraykey, mixed>>(dict[]);
    $capture = async (Request $request) ==> {
        $seen->value = $request->all();
        return new Response('', 204);
    };
    $config = new Middleware();
    $chained = $config
        ->trimStrings(vec['keep_*'], vec[$r ==> $r->path === '/raw'])
        ->convertEmptyStringsToNull(vec[$r ==> $r->path === '/raw']);
    $trim = new \Illuminate\Foundation\Http\Middleware\TrimStrings();
    $empty =
        new \Illuminate\Foundation\Http\Middleware\ConvertEmptyStringsToNull();
    $form = dict[
        'name' => '  Ada  ',
        'password' => ' secret ',
        'keep_me' => ' x ',
        'blank' => '   ',
        'tags' => vec[' a ', ''],
        'nested' => dict['inner' => ' b '],
    ];
    $request =
        new Request('POST', '/form', '', dict[], dict[], dict[], '', $form);
    await $trim->handle($request, $r ==> $empty->handle($r, $capture));
    $trimmed = $seen->value;
    $raw = new Request('POST', '/raw', '', dict[], dict[], dict[], '', $form);
    await $trim->handle($raw, $r ==> $empty->handle($r, $capture));
    $untouched = $seen->value;
    $json = new Request(
        'POST',
        '/json',
        '{"title":" T ","none":""}',
        dict['content-type' => 'application/json'],
    );
    await $trim->handle($json, $r ==> $empty->handle($r, $capture));
    $fromJson = $seen->value;
    $query = new Request(
        'GET',
        '/search',
        '',
        dict[],
        dict[],
        dict['q' => ' term ', 'page' => ''],
    );
    await $trim->handle($query, $r ==> $empty->handle($r, $capture));
    $fromQuery = $seen->value;
    \Illuminate\Foundation\Http\Middleware\TrimStrings::flushState();
    \Illuminate\Foundation\Http\Middleware\ConvertEmptyStringsToNull::flushState();
    invariant(
        $chained === $config &&
            $trimmed ===
                dict[
                    'name' => 'Ada',
                    'password' => ' secret ',
                    'keep_me' => ' x ',
                    'blank' => null,
                    'tags' => vec['a', null],
                    'nested' => dict['inner' => 'b'],
                ] &&
            $untouched === $form &&
            $fromJson === dict['title' => 'T', 'none' => null] &&
            $fromQuery === dict['q' => 'term', 'page' => null],
        'Input transforms trim strings and turn empty strings into null',
    );
}

async function trust_hosts_contract(): Awaitable<void> {
    $app = Application::configure()->create();
    $app->detectEnvironment(() ==> 'production');
    $guard =
        new \Illuminate\Http\Middleware\TrustHosts($app, 'https://example.com');
    $ok = async (Request $_) ==> new Response('', 204);
    $status = async (string $host) ==> {
        try {
            return (
                await $guard->handle(
                    new Request('GET', '/', '', dict['host' => $host]),
                    $ok,
                )
            )->status;
        } catch (\Hacklar\HttpError $error) {
            return $error->status;
        }
    };
    $defaults = vec[
        await $status('example.com'),
        await $status('api.example.com'),
        await $status('evil.test'),
    ];
    $config = new Middleware();
    $chained = $config->trustHosts(vec['^partner\\.test$'], false);
    $explicit = vec[
        await $status('partner.test'),
        await $status('api.example.com'),
    ];
    $config->trustHosts(() ==> vec['^dyn\\.test$'])->trustHosts(null, false);
    $exact = vec[await $status('example.com'), await $status('a.example.com')];
    \Illuminate\Http\Middleware\TrustHosts::at(() ==> vec['^dyn\\.test$']);
    $dynamic = vec[await $status('dyn.test'), await $status('b.example.com')];
    $app->detectEnvironment(() ==> 'local');
    $local = await $status('anything.test');
    \Illuminate\Http\Middleware\TrustHosts::flushState();
    invariant(
        $chained === $config &&
            $defaults === vec[204, 204, 400] &&
            $explicit === vec[204, 400] &&
            $exact === vec[204, 400] &&
            $dynamic === vec[204, 204] &&
            $local === 204,
        'TrustHosts accepts configured hosts and application subdomains',
    );
}
