namespace Hacklar;

use type Illuminate\Container\Container;
use type Illuminate\Routing\{
    ControllerDispatcher,
    ControllerMethod,
    RouteMiddleware,
};

enum ResourceAction: string as string {
    INDEX = 'index';
    CREATE = 'create';
    STORE = 'store';
    SHOW = 'show';
    EDIT = 'edit';
    UPDATE = 'update';
    DESTROY = 'destroy';
}

final class ResourceController {
    private function __construct(
        private dict<string, ControllerAction> $actions,
    ) {}

    public static function forType<<<__Enforceable>> reify T as nonnull>(
        Container $container,
        dict<ResourceAction, ControllerMethod<T>> $actions,
        dict<ResourceAction, vec<RouteMiddleware>> $middleware = dict[],
    ): ResourceController {
        $dispatcher = new ControllerDispatcher($container);
        $controller = \HH\ReifiedGenerics\get_classname<T>();
        $definitions = dict[];
        foreach ($actions as $method => $action) {
            $definitions[$method] = new ControllerAction(
                $controller,
                $method,
                $request ==> $dispatcher->dispatch<T>($request, $action),
                $middleware[$method] ?? vec[],
            );
        }
        return new self($definitions);
    }

    public function actions(): dict<string, ControllerAction> {
        return $this->actions;
    }
}
