namespace Illuminate\Routing;

use type Hacklar\{
    ControllerAction,
    ControllerActions,
    DeclaredControllerMiddleware,
    InvokableController,
};
use type Illuminate\Container\Container;
use type Illuminate\Http\Request;
use type Illuminate\Routing\Controllers\HasMiddleware;

final class RouteAction {
    public static function parse(
        RouteHandlerInput $action,
        ?ControllerActions $controller,
    ): RouteHandler {
        if (!($action is string)) return $action;
        if ($controller is null)
            throw new \InvalidArgumentException(
                'A named controller action requires a controller group',
            );
        return $controller->action($action);
    }

    public static function makeInvokable<
        <<__Enforceable>> reify T as InvokableController,
    >(
        Container $container,
        vec<RouteMiddleware> $middleware = vec[],
    ): ControllerAction {
        return self::invokableUsing<T>($container, $middleware, null);
    }

    public static function makeInvokableWithMiddleware<
        <<__Enforceable>> reify T as HasMiddleware,
    >(
        Container $container,
        vec<RouteMiddleware> $middleware = vec[],
    ): ControllerAction where T as InvokableController {
        $controller = \HH\ReifiedGenerics\get_class_from_type<T>();
        return self::invokableUsing<T>(
            $container,
            $middleware,
            () ==> $controller::middleware(),
        );
    }

    private static function invokableUsing<
        <<__Enforceable>> reify T as InvokableController,
    >(
        Container $container,
        vec<RouteMiddleware> $middleware,
        ?DeclaredControllerMiddleware $declaredMiddleware,
    ): ControllerAction {
        $resolve = (): nonnull ==> $container->make<T>();
        $call = (nonnull $instance, Request $request) ==>
            ($instance as T)->invoke($request);
        return new ControllerAction(
            \HH\ReifiedGenerics\get_classname<T>(),
            '__invoke',
            $request ==> $call($resolve(), $request),
            $middleware,
            $declaredMiddleware,
            $resolve,
            $call,
        );
    }
}
