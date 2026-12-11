namespace Hacklar;

use type HackCompat\{Handler, Middleware, MiddlewareEntry};

use namespace HH\Lib\{C, Vec};
use type Illuminate\Http\Request;

final class HttpMiddlewareStack {
    private vec<MiddlewareEntry> $global = vec[];
    private vec<MiddlewareEntry> $route = vec[];
    private bool $disabled = false;
    private vec<MiddlewareEntry> $excluded = vec[];

    // Skip the global and route middleware, as Laravel's middleware.disable
    // binding does for tests.
    public function disable(): void {
        $this->disabled = true;
        $this->global = vec[];
        $this->route = vec[];
    }

    public function isDisabled(): bool {
        return $this->disabled;
    }

    // Skip only the given middleware, as the testing
    // withoutMiddleware($middleware) does. Terminable middleware match by
    // class, as Laravel's pass-through binding replaces a class.
    public function exclude(vec<MiddlewareEntry> $middleware): void {
        $this->excluded = $middleware;
        $this->global = $this->filter($this->global);
        $this->route = $this->filter($this->route);
    }

    public function selectGlobal(vec<MiddlewareEntry> $middleware): void {
        $this->global = $this->disabled ? vec[] : $this->filter($middleware);
        $this->route = vec[];
    }

    public function selectRoute(vec<MiddlewareEntry> $middleware): void {
        $this->route = $this->disabled ? vec[] : $this->filter($middleware);
    }

    // The selected route middleware, which the route runs.
    public function routeMiddleware(): vec<MiddlewareEntry> {
        return $this->route;
    }

    private function filter(
        vec<MiddlewareEntry> $middleware,
    ): vec<MiddlewareEntry> {
        if (C\is_empty($this->excluded)) return $middleware;
        return Vec\filter(
            $middleware,
            $entry ==> !C\any(
                $this->excluded,
                $excluded ==> $excluded === $entry ||
                    (
                        $entry is TerminableMiddleware &&
                        $excluded is TerminableMiddleware &&
                        \get_class($entry) === \get_class($excluded)
                    ),
            ),
        );
    }

    public function globalHandlers(): vec<Middleware> {
        return self::handlers($this->global);
    }

    public static function handlers(
        vec<MiddlewareEntry> $middleware,
    ): vec<Middleware> {
        return Vec\map(
            $middleware,
            $entry ==> $entry is TerminableMiddleware
                ? (
                    (Request $request, Handler $next) ==>
                        $entry->handle($request, $next)
                )
                : $entry,
        );
    }

    public function terminators(): vec<TerminableMiddleware> {
        $selected = vec[];
        foreach (Vec\concat($this->route, $this->global) as $entry) {
            if ($entry is TerminableMiddleware) $selected[] = $entry;
        }
        return $selected;
    }
}
