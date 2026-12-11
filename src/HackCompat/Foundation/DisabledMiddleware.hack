namespace HackCompat\Foundation;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Routing\RouteMiddleware;

/**
 * Laravel's withoutMiddleware(Foo::class) binds a pass-through handler
 * under each middleware class. Middleware here are typed entries
 * (closures, terminable middleware objects and alias references) rather
 * than container-built classes, so the testing helper records the given
 * entries in this binding and the application drops them from the global
 * and route middleware it selects.
 */
final class DisabledMiddleware {
    public function __construct(private vec<RouteMiddleware> $entries) {}

    public function entries(): vec<RouteMiddleware> {
        return $this->entries;
    }

    public function with(vec<RouteMiddleware> $entries): DisabledMiddleware {
        $added = Vec\filter(
            $entries,
            $entry ==> !C\contains($this->entries, $entry),
        );
        return new DisabledMiddleware(Vec\concat($this->entries, $added));
    }

    public function without(vec<RouteMiddleware> $entries): DisabledMiddleware {
        return new DisabledMiddleware(Vec\filter(
            $this->entries,
            $entry ==> !C\contains($entries, $entry),
        ));
    }
}
