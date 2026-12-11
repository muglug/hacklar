namespace Illuminate\Routing;

use type Hacklar\RouteModelBinding;
use type Illuminate\Database\Eloquent\ModelNotFoundException;

// An explicit binder: the parameter's raw value and the route it belongs to.
type RouteBinder = (function(string, ?Route): Awaitable<mixed>);

final class RouteBinding {
    // Laravel also accepts a 'Class@method' string resolved through the
    // container; here a binder is always a closure.
    public static function forCallback(RouteBinder $binder): RouteBinder {
        return $binder;
    }

    // Laravel resolves the model through resolveRouteBinding(); here the
    // model's RouteModelBinding resolves it, through its soft-deletable
    // resolver when the route allows trashed bindings.
    public static function forModel(
        RouteModelBinding $binding,
        ?(function(string): Awaitable<mixed>) $callback = null,
    ): RouteBinder {
        return async (string $value, ?Route $route): Awaitable<mixed> ==> {
            if ($route?->allowsTrashedBindings() ?? false) {
                $model = await $binding->resolveSoftDeletable($value, null);
            } else {
                $model = await $binding->resolve($value, null);
            }
            if ($model is nonnull) return $model;
            if ($callback is nonnull) return await $callback($value);
            throw (new ModelNotFoundException())->setModel($binding->model());
        };
    }
}
