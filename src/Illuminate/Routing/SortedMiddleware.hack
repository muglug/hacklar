namespace Illuminate\Routing;

use namespace HH\Lib\{C, Vec};
use type HackCompat\MiddlewareEntry;

type MiddlewarePriorityEdit = shape(
    'anchors' => vec<RouteMiddleware>,
    'middleware' => RouteMiddleware,
);

final class SortedMiddleware {
    private vec<MiddlewareEntry> $items = vec[];

    public function __construct(
        vec<MiddlewareEntry> $priorityMap,
        vec<MiddlewareEntry> $middlewares,
    ) {
        $this->items = $this->sortMiddleware($priorityMap, $middlewares);
    }

    public function all(): vec<MiddlewareEntry> {
        return $this->items;
    }

    protected function sortMiddleware(
        vec<MiddlewareEntry> $priorityMap,
        vec<MiddlewareEntry> $middlewares,
    ): vec<MiddlewareEntry> {
        $sorted = vec[];
        foreach ($middlewares as $middleware) {
            $rank = $this->priorityMapIndex($priorityMap, $middleware);
            $end = C\count($sorted);
            $position = $end;
            if ($rank is nonnull) {
                // Move just before the first earlier entry that has lower priority.
                for ($i = $end - 1; $i >= 0; $i--) {
                    $prior = $sorted[$i][1];
                    if ($prior is null) continue;
                    if ($prior <= $rank) break;
                    $position = $i;
                }
            }
            $entry = tuple($middleware, $rank);
            if ($position === $end) {
                $sorted[] = $entry;
            } else {
                $sorted = Vec\concat(
                    Vec\take($sorted, $position),
                    vec[$entry],
                    Vec\drop($sorted, $position),
                );
            }
        }
        return Vec\map($sorted, $entry ==> $entry[0]);
    }

    protected function priorityMapIndex(
        vec<MiddlewareEntry> $priorityMap,
        MiddlewareEntry $middleware,
    ): ?int {
        return C\find_key($priorityMap, $ranked ==> $ranked === $middleware);
    }
}
