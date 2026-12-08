namespace Illuminate\Routing;

type ControllerMiddlewareEntry = shape(
    'middleware' => RouteMiddleware,
    'options' => ControllerMiddlewareOptions,
);

/**
 * Laravel's base Controller. middleware() registers middleware from the
 * constructor, and the route reads getMiddleware() from the controller it
 * resolves before running the middleware, as Laravel does. callAction()
 * and __call() dispatch methods by name, which Hack does not do without
 * reflection; a route calls its controller through the typed method
 * closure ControllerActions registers.
 */
abstract class Controller {
    protected vec<ControllerMiddlewareEntry> $middleware = vec[];

    // Register middleware on the controller.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function middleware(
        RouteMiddlewareList $middleware,
        ControllerMiddlewareFilters $options = shape(
            'only' => null,
            'except' => null,
        ),
    ): ControllerMiddlewareOptions {
        $handle = new ControllerMiddlewareOptions($options);
        foreach ($middleware is vec<_> ? $middleware : vec[$middleware] as $m)
            $this->middleware[] =
                shape('middleware' => $m, 'options' => $handle);
        return $handle;
    }

    // Get the middleware assigned to the controller.
    public function getMiddleware(): vec<ControllerMiddlewareEntry> {
        return $this->middleware;
    }
}
