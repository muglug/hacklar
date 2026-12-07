namespace Illuminate\Foundation\Http;

use type Illuminate\Contracts\Http\Kernel as HttpKernel;
use type Illuminate\Foundation\Application;
use type Illuminate\Foundation\Events\Terminating;
use type Illuminate\Foundation\Http\Events\RequestHandled;
use namespace HH\Lib\{C, Vec};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\RouteMiddleware;
use type HackCompat\MiddlewareEntry;
use type Hacklar\HttpLifecycleEvents;

final class Kernel implements HttpKernel {
    use \Illuminate\Support\InteractsWithTime;
    public function __construct(private Application $app) {}

    public function bootstrap(): void {
        $this->app->bootstrapHttp();
    }

    public function handle(Request $request): Awaitable<Response> {
        return $this->app->runWithRequest($request, async () ==> {
            $response = await $this->app->handle($request);
            await $this->app
                ->service<HttpLifecycleEvents>()
                ->dispatcher
                ->dispatch(new RequestHandled($request, $response));
            return $response;
        });
    }

    public async function terminate(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        await $this->app->runWithRequest($request, async () ==> {
            await $this->app
                ->service<HttpLifecycleEvents>()
                ->dispatcher
                ->dispatch(new Terminating());
            await $this->terminateMiddleware($request, $response);
            await $request->deferred->run();
            await $this->app->terminate();
        });
        await $this->app->runWithRequest(
            $request,
            () ==> $request->afterResponseCallbacks->run(),
            false,
        );
    }

    protected async function terminateMiddleware(
        Request $request,
        Response $response,
    ): Awaitable<void> {
        foreach ($request->middlewareStack->terminators() as $middleware) {
            await $middleware->terminate($request, $response);
        }
    }

    public function getApplication(): Application {
        return $this->app;
    }

    // Laravel keeps the middleware stacks on the kernel and syncs them to
    // the router. Here the application owns the global stack and the
    // router owns groups, aliases and priority; these methods edit them.
    public function getGlobalMiddleware(): vec<MiddlewareEntry> {
        return $this->app->getGlobalMiddleware();
    }

    public function setGlobalMiddleware(
        vec<MiddlewareEntry> $middleware,
    ): this {
        $this->app->setGlobalMiddleware($middleware);
        return $this;
    }

    public function hasMiddleware(MiddlewareEntry $middleware): bool {
        return C\contains($this->app->getGlobalMiddleware(), $middleware);
    }

    public function pushMiddleware(MiddlewareEntry $middleware): this {
        if (!$this->hasMiddleware($middleware))
            $this->app->setGlobalMiddleware(
                Vec\concat($this->app->getGlobalMiddleware(), vec[$middleware]),
            );
        return $this;
    }

    public function prependMiddleware(MiddlewareEntry $middleware): this {
        if (!$this->hasMiddleware($middleware))
            $this->app->setGlobalMiddleware(
                Vec\concat(vec[$middleware], $this->app->getGlobalMiddleware()),
            );
        return $this;
    }

    public function getMiddlewareGroups(): dict<string, vec<RouteMiddleware>> {
        return $this->app->router()->getMiddlewareGroups();
    }

    public function setMiddlewareGroups(
        dict<string, vec<RouteMiddleware>> $groups,
    ): this {
        $router = $this->app->router()->flushMiddlewareGroups();
        foreach ($groups as $name => $middleware)
            $router->middlewareGroup($name, $middleware);
        return $this;
    }

    public function appendMiddlewareToGroup(
        string $group,
        RouteMiddleware $middleware,
    ): this {
        $this->requireGroup($group)->pushMiddlewareToGroup($group, $middleware);
        return $this;
    }

    public function prependMiddlewareToGroup(
        string $group,
        RouteMiddleware $middleware,
    ): this {
        $this->requireGroup($group)
            ->prependMiddlewareToGroup($group, $middleware);
        return $this;
    }

    private function requireGroup(string $group): \Illuminate\Routing\Router {
        $router = $this->app->router();
        if (!$router->hasMiddlewareGroup($group))
            throw new \InvalidArgumentException(
                'The ['.$group.'] middleware group has not been defined.',
            );
        return $router;
    }

    public function getMiddlewareAliases(): dict<string, MiddlewareEntry> {
        return $this->app->router()->getMiddleware();
    }

    public function getRouteMiddleware(): dict<string, MiddlewareEntry> {
        return $this->getMiddlewareAliases();
    }

    public function setMiddlewareAliases(
        dict<string, MiddlewareEntry> $aliases,
    ): this {
        $router = $this->app->router();
        foreach ($aliases as $name => $middleware)
            $router->aliasMiddleware($name, $middleware);
        return $this;
    }

    public function getMiddlewarePriority(): vec<RouteMiddleware> {
        return $this->app->router()->getMiddlewarePriority();
    }

    public function setMiddlewarePriority(
        vec<RouteMiddleware> $priority,
    ): this {
        $this->app
            ->router()
            ->configureMiddlewarePriority($priority, vec[], vec[]);
        return $this;
    }

    public function prependToMiddlewarePriority(
        RouteMiddleware $middleware,
    ): this {
        $priority = $this->getMiddlewarePriority();
        if (!C\contains($priority, $middleware))
            $this->setMiddlewarePriority(
                Vec\concat(vec[$middleware], $priority),
            );
        return $this;
    }

    public function appendToMiddlewarePriority(
        RouteMiddleware $middleware,
    ): this {
        $priority = $this->getMiddlewarePriority();
        if (!C\contains($priority, $middleware))
            $this->setMiddlewarePriority(
                Vec\concat($priority, vec[$middleware]),
            );
        return $this;
    }

    public function addToMiddlewarePriorityBefore(
        vec<RouteMiddleware> $before,
        RouteMiddleware $middleware,
    ): this {
        return
            $this->addToMiddlewarePriorityRelative($before, $middleware, false);
    }

    public function addToMiddlewarePriorityAfter(
        vec<RouteMiddleware> $after,
        RouteMiddleware $middleware,
    ): this {
        return
            $this->addToMiddlewarePriorityRelative($after, $middleware, true);
    }

    protected function addToMiddlewarePriorityRelative(
        vec<RouteMiddleware> $existing,
        RouteMiddleware $middleware,
        bool $after,
    ): this {
        $edit = shape('anchors' => $existing, 'middleware' => $middleware);
        $this->app->router()->configureMiddlewarePriority(
            vec[],
            $after ? vec[$edit] : vec[],
            $after ? vec[] : vec[$edit],
        );
        return $this;
    }
}
