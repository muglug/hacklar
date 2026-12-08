namespace Illuminate\Routing\Attributes\Controllers;

// Laravel's WithoutMiddleware attribute; as with Middleware, one attribute
// per declaration takes a list of names.
final class WithoutMiddleware
    implements \HH\ClassAttribute, \HH\MethodAttribute {
    public vec<string> $middleware;

    public function __construct(
        ControllerMiddlewareNames $middleware,
        public ?vec<string> $only = null,
        public ?vec<string> $except = null,
    ) {
        $this->middleware =
            $middleware is string ? vec[$middleware] : $middleware;
    }
}
