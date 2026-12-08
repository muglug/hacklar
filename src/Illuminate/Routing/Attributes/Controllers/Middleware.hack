namespace Illuminate\Routing\Attributes\Controllers;

case type ControllerMiddlewareNames = string | vec<string>;

/**
 * Laravel's controller Middleware attribute. Hack attributes cannot repeat
 * on one declaration, so one attribute takes a list of middleware names
 * that share its only/except options, and the arguments are positional.
 * Names are middleware aliases, or middleware groups when the router has
 * a group by that name; Laravel's closures cannot be attribute arguments.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Authorize extends it, as in Laravel. */
class Middleware implements \HH\ClassAttribute, \HH\MethodAttribute {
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
