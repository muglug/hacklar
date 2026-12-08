namespace Illuminate\Container\Attributes;

use type Illuminate\Container\Container;
use type Illuminate\Http\Request;

// A parameter of the current request's route. Laravel defaults the name
// to the reflected parameter's; the container does not reflect on
// parameters here, so the name is required.
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class RouteParameter
    implements \Illuminate\Contracts\Container\ContextualAttribute<mixed> {
    public function __construct(public string $parameter) {}

    public function resolve(Container $container): mixed {
        return
            $container->make<Request>()->route()?->parameter($this->parameter);
    }
}
