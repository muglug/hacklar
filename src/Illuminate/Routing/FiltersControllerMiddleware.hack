namespace Illuminate\Routing;

use namespace HH\Lib\C;

type ControllerMiddlewareFilters = shape(
    'only' => ?vec<string>,
    'except' => ?vec<string>,
);

trait FiltersControllerMiddleware {
    public static function methodExcludedByOptions(
        string $method,
        ControllerMiddlewareFilters $options,
    ): bool {
        $only = $options['only'];
        return ($only is nonnull && !C\contains($only, $method)) ||
            C\contains($options['except'] ?? vec[], $method);
    }
}
