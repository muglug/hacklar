namespace Hacklar;

use type HackCompat\{Handler, Middleware, MiddlewareEntry};

use namespace HH\Lib\Vec;
use type Illuminate\Http\Request;

final class HttpMiddlewareStack {
    private vec<MiddlewareEntry> $global = vec[];
    private vec<MiddlewareEntry> $route = vec[];

    public function selectGlobal(vec<MiddlewareEntry> $middleware): void {
        $this->global = $middleware;
        $this->route = vec[];
    }

    public function selectRoute(vec<MiddlewareEntry> $middleware): void {
        $this->route = $middleware;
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
