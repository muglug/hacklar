namespace Illuminate\Routing;

use type Illuminate\Container\Container;
use type Illuminate\Http\{Request, Response};

type ControllerMethod<T> = (function(T, Request): Awaitable<Response>);

final class ControllerDispatcher {
    public function __construct(private Container $container) {}

    public function dispatch<<<__Enforceable>> reify T as nonnull>(
        Request $request,
        ControllerMethod<T> $method,
    ): Awaitable<Response> {
        return $method($this->container->make<T>(), $request);
    }
}
