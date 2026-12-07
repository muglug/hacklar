namespace Hacklar\Routing;

use type Hacklar\Container\Container;
use type Hacklar\Http\{Request, Response};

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
