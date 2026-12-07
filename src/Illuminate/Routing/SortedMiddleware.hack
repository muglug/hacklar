namespace Illuminate\Routing;

use namespace HH\Lib\{C, Vec};
use type HackCompat\MiddlewareEntry;

type MiddlewarePriorityEdit = shape(
    'anchors' => vec<RouteMiddleware>,
    'middleware' => RouteMiddleware,
);

final class SortedMiddleware
    extends \Illuminate\Support\Collection<int, MiddlewareEntry> {

    public function __construct(
        vec<MiddlewareEntry> $priorityMap,
        vec<MiddlewareEntry> $middlewares,
    ) {
        parent::__construct();
        $this->items = dict($this->sortMiddleware($priorityMap, $middlewares));
    }

    // Laravel's algorithm: whenever an entry outranks the last ranked entry
    // before it, move it in front of that entry and start again; then drop
    // repeated entries. Entries missing from the priority map stay put.
    protected function sortMiddleware(
        vec<MiddlewareEntry> $priorityMap,
        vec<MiddlewareEntry> $middlewares,
    ): vec<MiddlewareEntry> {
        $lastIndex = 0;
        $lastPriorityIndex = null;
        foreach ($middlewares as $index => $middleware) {
            $priorityIndex = $this->priorityMapIndex($priorityMap, $middleware);
            if ($priorityIndex is null) continue;
            if (
                $lastPriorityIndex is nonnull &&
                $priorityIndex < $lastPriorityIndex
            ) {
                return $this->sortMiddleware(
                    $priorityMap,
                    $this->moveMiddleware($middlewares, $index, $lastIndex),
                );
            }
            $lastIndex = $index;
            $lastPriorityIndex = $priorityIndex;
        }
        return self::uniqueMiddleware($middlewares);
    }

    protected function moveMiddleware(
        vec<MiddlewareEntry> $middlewares,
        int $from,
        int $to,
    ): vec<MiddlewareEntry> {
        $moving = $middlewares[$from];
        $without = Vec\concat(
            Vec\take($middlewares, $from),
            Vec\drop($middlewares, $from + 1),
        );
        return Vec\concat(
            Vec\take($without, $to),
            vec[$moving],
            Vec\drop($without, $to),
        );
    }

    // Router::uniqueMiddleware for resolved handlers, compared by identity.
    private static function uniqueMiddleware(
        vec<MiddlewareEntry> $middlewares,
    ): vec<MiddlewareEntry> {
        $unique = vec[];
        foreach ($middlewares as $middleware)
            if (!C\contains($unique, $middleware)) $unique[] = $middleware;
        return $unique;
    }

    protected function priorityMapIndex(
        vec<MiddlewareEntry> $priorityMap,
        MiddlewareEntry $middleware,
    ): ?int {
        return C\find_key($priorityMap, $ranked ==> $ranked === $middleware);
    }
}
