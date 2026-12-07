namespace Illuminate\Routing;

use namespace HH\Lib\C;
use type Illuminate\Database\Eloquent\ModelNotFoundException;

final class ImplicitRouteBinding {
    public static async function resolveForRoute(
        Route $route,
    ): Awaitable<void> {
        $bindings = $route->modelBindings();
        $parent = null;
        foreach ($route->parameters() as $name => $value) {
            $binding = $bindings[$name] ?? null;
            if ($binding is null) {
                $parent = null;
                continue;
            }

            if (!($value is string)) {
                invariant(
                    $value is nonnull &&
                        \is_a($value, (string)$binding->model()),
                    'Expected a route key or %s for parameter %s',
                    $binding->model(),
                    $name,
                );
                $parent = $value;
                continue;
            }

            $field = $route->bindingFieldFor($name);
            if (
                $parent is nonnull &&
                !$route->preventsScopedBindings() &&
                (
                    $route->enforcesScopedBindings() ||
                    C\contains_key($route->bindingFields(), $name)
                )
            ) {
                $model = await $binding->resolveChild($parent, $value, $field);
            } else {
                $model = await $binding->resolve($value, $field);
            }
            if ($model is null)
                throw (new ModelNotFoundException())->setModel(
                    $binding->model(),
                    $value,
                );

            $route->setParameter($name, $model);
            $parent = $model;
        }
    }
}
