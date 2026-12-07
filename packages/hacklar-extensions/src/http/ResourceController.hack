namespace Hacklar;

use type Hacklar\Container\Container;
use type Hacklar\Routing\{ControllerMethod, RouteMiddleware};

use type Hacklar\Routing\Controllers\HasMiddleware;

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
        return new self(
            ControllerActions::forType<T>($container, $actions, $middleware)
                ->actions(),
        );
    }

    public static function forTypeWithMiddleware<
        <<__Enforceable>> reify T as HasMiddleware,
    >(
        Container $container,
        dict<ResourceAction, ControllerMethod<T>> $actions,
        dict<ResourceAction, vec<RouteMiddleware>> $middleware = dict[],
    ): ResourceController {
        return new self(
            ControllerActions::forTypeWithMiddleware<T>(
                $container,
                $actions,
                $middleware,
            )
                ->actions(),
        );
    }

    public function actions(): dict<string, ControllerAction> {
        return $this->actions;
    }
}
