namespace Hacklar;

use type Illuminate\Container\Container;
use type Illuminate\Routing\{
    ControllerDispatcher,
    ControllerMethod,
    RouteMiddleware,
};

use type Illuminate\Routing\Controllers\HasMiddleware;

final class ControllerActions {
    private function __construct(
        private classname<nonnull> $controller,
        private dict<string, ControllerAction> $actions,
    ) {}

    public static function forType<<<__Enforceable>> reify T as nonnull>(
        Container $container,
        dict<string, ControllerMethod<T>> $actions,
        dict<string, vec<RouteMiddleware>> $middleware = dict[],
    ): ControllerActions {
        return self::forTypeUsing<T>($container, $actions, $middleware, null);
    }

    public static function forTypeWithMiddleware<
        <<__Enforceable>> reify T as HasMiddleware,
    >(
        Container $container,
        dict<string, ControllerMethod<T>> $actions,
        dict<string, vec<RouteMiddleware>> $middleware = dict[],
    ): ControllerActions {
        $controller = \HH\ReifiedGenerics\get_class_from_type<T>();
        return self::forTypeUsing<T>(
            $container,
            $actions,
            $middleware,
            () ==> $controller::middleware(),
        );
    }

    private static function forTypeUsing<<<__Enforceable>> reify T as nonnull>(
        Container $container,
        dict<string, ControllerMethod<T>> $actions,
        dict<string, vec<RouteMiddleware>> $middleware,
        ?DeclaredControllerMiddleware $declaredMiddleware,
    ): ControllerActions {
        $dispatcher = new ControllerDispatcher($container);
        $controller = \HH\ReifiedGenerics\get_classname<T>();
        $definitions = dict[];
        foreach ($actions as $method => $action) {
            $definitions[$method] = new ControllerAction(
                $controller,
                $method,
                $request ==> $dispatcher->dispatch<T>($request, $action),
                $middleware[$method] ?? vec[],
                $declaredMiddleware,
            );
        }
        return new self($controller, $definitions);
    }

    public function action(string $method): ControllerAction {
        $action = $this->actions[$method] ?? null;
        if ($action is null)
            throw new \InvalidArgumentException(
                'Unregistered controller action '.$this->controller.'@'.$method,
            );
        return $action;
    }

    public function actions(): dict<string, ControllerAction> {
        return $this->actions;
    }
}
