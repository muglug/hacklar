namespace Illuminate\Routing;

use type Illuminate\Routing\Controllers\ControllerMethodList;

// Laravel's ControllerMiddlewareOptions, which writes through a reference
// to the controller's options array; here the controller keeps this object
// and reads its options when the middleware is gathered.
final class ControllerMiddlewareOptions {
    public function __construct(
        protected ControllerMiddlewareFilters $options = shape(
            'only' => null,
            'except' => null,
        ),
    ) {}

    // Set the controller methods the middleware should apply to.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function only(ControllerMethodList $methods): this {
        $this->options['only'] = $methods is string ? vec[$methods] : $methods;
        return $this;
    }

    // Set the controller methods the middleware should exclude.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function except(ControllerMethodList $methods): this {
        $this->options['except'] =
            $methods is string ? vec[$methods] : $methods;
        return $this;
    }

    public function options(): ControllerMiddlewareFilters {
        return $this->options;
    }
}
