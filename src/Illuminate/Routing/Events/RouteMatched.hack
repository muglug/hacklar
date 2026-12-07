namespace Illuminate\Routing\Events;

// Dispatched after the router matches a request, before route middleware.
final class RouteMatched {
    public function __construct(
        public \Illuminate\Routing\Route $route,
        public \Illuminate\Http\Request $request,
    ) {}
}
