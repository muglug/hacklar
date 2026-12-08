namespace Hacklar;

use type HackCompat\{Handler, Middleware, MiddlewareEntry};

use namespace HH\Lib\Vec;
use type Illuminate\Http\Request;

final class HttpMiddlewareStack {
    private vec<MiddlewareEntry> $global = vec[];
    private vec<MiddlewareEntry> $route = vec[];
    private bool $disabled = false;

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

    public function selectGlobal(vec<MiddlewareEntry> $middleware): void {
        $this->global = $this->disabled ? vec[] : $middleware;
        $this->route = vec[];
    }

    public function selectRoute(vec<MiddlewareEntry> $middleware): void {
        $this->route = $this->disabled ? vec[] : $middleware;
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
