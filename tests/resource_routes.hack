namespace Lara\Test;

use namespace HH\Lib\{Str, Vec};
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\Router;
use type Lara\Method;

function resource_route_action(
    string $action,
    string $parameter = 'id',
): \Lara\Handler {
    return async (Request $request) ==> {
        $route = $request->route() as nonnull;
        $value = $route->originalParameter($parameter);
        return new Response(
            200,
            $action.($value is null ? '' : ':'.$value),
            dict[
                'X-Route-Name' => $route->getName() ?? '',
                'X-Route-Methods' => Str\join($route->methods(), ', '),
            ],
        );
    };
}

<<__EntryPoint>>
async function resource_route_tests(): Awaitable<void> {
    $app = Application::configure()->withRouting(($router, $_services) ==> {
        $router->group(
            '/v2',
            'v2.',
            vec[
                async (Request $request, \Lara\Handler $next) ==> {
                    $response = await $next($request);
                    $response->headers['X-Group'] = 'v2';
                    return $response;
                },
            ],
            (Router $group) ==> {
                $resource = $group->resource(
                    'members',
                    '/members',
                    shape(
                        'index' => resource_route_action('index'),
                        'create' => resource_route_action('create'),
                        'store' => resource_route_action('store'),
                        'show' => resource_route_action('show', 'member_key'),
                        'edit' => resource_route_action('edit', 'member_key'),
                        'update' => resource_route_action('update', 'member_key'),
                        'destroy' => resource_route_action('destroy', 'member_key'),
                    ),
                    shape(
                        'names' => dict['update' => 'members.replace'],
                        'parameters' => dict['members' => 'member-key'],
                        'middleware' => vec[async (
                            Request $request,
                            \Lara\Handler $next,
                        ) ==> {
                            $response = await $next($request);
                            $response->headers['X-Resource'] = 'members';
                            return $response;
                        }],
                    ),
                );
                $group->where(
                    'v2.members.replace',
                    'member_key',
                    $value ==> $value === 'desk 1',
                );
                invariant(
                    Vec\map($resource, $route ==> $route->getName()) ===
                        vec[
                            'v2.members.index',
                            'v2.members.create',
                            'v2.members.store',
                            'v2.members.show',
                            'v2.members.edit',
                            'v2.members.replace',
                            'v2.members.destroy',
                        ] &&
                        Vec\map($group->getRoutes(), $route ==> $route->getName()) ===
                            Vec\map($resource, $route ==> $route->getName()) &&
                        $resource[5]->methods() === vec[Method::PUT, Method::PATCH],
                    'Active routes retain canonical action order and one shared update route',
                );
                invariant(
                    $group->url('v2.members.create', dict[]) === '/v2/members/create' &&
                        $group->url('v2.members.show', dict['member_key' => 'desk 1']) ===
                            '/v2/members/desk%201' &&
                        $group->url(
                            'v2.members.replace',
                            dict['member_key' => 'desk 1'],
                        ) ===
                            '/v2/members/desk%201' &&
                        $group->url('v2.members.edit', dict['member_key' => 'desk 1']) ===
                            '/v2/members/desk%201/edit',
                    'Named resource URLs use the group prefix, action name, and renamed parameter',
                );
            },
        );
        $drafts = $router->resource(
            'drafts',
            '/drafts',
            shape(
                'index' => resource_route_action('draft index'),
                'update' => resource_route_action('draft update'),
            ),
            shape(
                'only' => vec['update', 'index', 'show'],
                'except' => vec['show'],
                'names' => 'writing',
                'as' => 'admin',
            ),
        );
        invariant(
            Vec\map($drafts, $route ==> $route->getName()) ===
                vec['admin.writing.index', 'admin.writing.update'] &&
                $router->url('admin.writing.update', dict['id' => '7']) === '/drafts/7',
            'Only and except filter the default order while retaining the configured names',
        );
        $router->apiResource('people', '/people', shape(
            'index' => resource_route_action('people index'),
            'store' => resource_route_action('people store'),
            'show' => resource_route_action('people show'),
            'update' => resource_route_action('people update'),
            'destroy' => resource_route_action('people destroy'),
        ));
        invariant(
            $router->url('people.update', dict['id' => '3']) === '/people/3',
            'API resource names keep the established id parameter',
        );
        $router->apiResource(
            'custom-people',
            '/custom-people',
            shape(
                'show' => resource_route_action('custom show', 'person'),
            ),
            shape(
                'only' => vec['show'],
                'names' => dict['show' => 'profiles.read'],
                'parameters' => dict['custom-people' => 'person'],
            ),
        );
        invariant(
            $router->url('profiles.read', dict['person' => '42']) ===
                '/custom-people/42',
            'API resources accept explicit action, name, and parameter options',
        );
        $multi = $router->match(
            vec[Method::POST, Method::GET],
            '/multi',
            resource_route_action('multi'),
        )
            ->name('multi');
        invariant(
            $multi->methods() === vec[Method::POST, Method::GET, Method::HEAD] &&
                $router->url('multi', dict[]) === '/multi',
            'A multi-verb route appends HEAD once and exposes one name',
        );
    })
        ->create();

    foreach (
        vec[
            tuple('GET', '/v2/members', 'index'),
            tuple('GET', '/v2/members/create', 'create'),
            tuple('POST', '/v2/members', 'store'),
            tuple('GET', '/v2/members/desk%201', 'show:desk 1'),
            tuple('GET', '/v2/members/desk%201/edit', 'edit:desk 1'),
            tuple('DELETE', '/v2/members/desk%201', 'destroy:desk 1'),
        ] as list($method, $path, $expected)
    ) {
        $response = await $app->handle(new Request($method, $path));
        invariant(
            $response->status === 200 &&
                $response->body === $expected &&
                ($response->headers['X-Group'] ?? '') === 'v2' &&
                ($response->headers['X-Resource'] ?? '') === 'members',
            'Resource action %s %s retains both middleware layers',
            $method,
            $path,
        );
    }
    foreach (vec['PUT', 'PATCH'] as $method) {
        $response =
            await $app->handle(new Request($method, '/v2/members/desk%201'));
        $blocked =
            await $app->handle(new Request($method, '/v2/members/wrong'));
        invariant(
            $response->body === 'update:desk 1' &&
                ($response->headers['X-Route-Name'] ?? '') ===
                    'v2.members.replace' &&
                ($response->headers['X-Route-Methods'] ?? '') ===
                    'PUT, PATCH' &&
                $blocked->status === 405,
            'Both update verbs dispatch and constrain the same named route',
        );
    }
    $withoutShow = await $app->handle(new Request('GET', '/drafts/7'));
    $withUpdate = await $app->handle(new Request('PATCH', '/drafts/7'));
    $legacy = await $app->handle(new Request('PATCH', '/people/3'));
    $noCreate = await $app->handle(new Request('GET', '/people/create'));
    $noEdit = await $app->handle(new Request('GET', '/people/3/edit'));
    $multi = await $app->handle(new Request('POST', '/multi'));
    $custom = await $app->handle(new Request('GET', '/custom-people/42'));
    invariant(
        $withoutShow->status === 405 &&
            $withUpdate->body === 'draft update:7' &&
            $legacy->body === 'people update:3' &&
            $noCreate->body === 'people show:create' &&
            $noEdit->status === 404 &&
            $multi->body === 'multi' &&
            $custom->body === 'custom show:42',
        'Filtered resource actions and the API resource retain their dispatch behavior',
    );
    echo "Typed resource routes passed\n";
}
