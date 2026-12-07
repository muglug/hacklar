namespace Illuminate\Http\Middleware;

use namespace HH\Lib\Str;
use type HackCompat\Http\CorsService;
use type Illuminate\Http\{Request, Response};

type CorsSkipCallback = (function(Request): bool);

// Laravel's `cors` config. `paths_by_host` stands in for the host keys
// Laravel allows inside `paths`: a host listed there uses its own paths.
type CorsOptions = shape(
    ?'paths' => vec<string>,
    ?'paths_by_host' => dict<string, vec<string>>,
    ?'allowed_methods' => vec<string>,
    ?'allowed_origins' => vec<string>,
    ?'allowed_origins_patterns' => vec<string>,
    ?'allowed_headers' => vec<string>,
    ?'exposed_headers' => vec<string>,
    ?'max_age' => ?int,
    ?'supports_credentials' => bool,
);

/**
 * Laravel reads the options from `config('cors')` and hands them to
 * fruitcake/php-cors's CorsService; here they are the constructor's, with
 * the defaults of Laravel's config/cors.php, and HackCompat\Http\CorsService
 * is the port of that service. As in fruitcake, a preflight always answers
 * 204 and the browser enforces the allowed origin, methods and headers it
 * reports.
 */
final class HandleCors {
    private static vec<CorsSkipCallback> $skipCallbacks = vec[];
    private vec<string> $paths;
    private dict<string, vec<string>> $pathsByHost;
    private CorsService $cors;

    public function __construct(CorsOptions $options = shape()) {
        $this->paths = $options['paths'] ?? vec['api/*', 'sanctum/csrf-cookie'];
        $this->pathsByHost = $options['paths_by_host'] ?? dict[];
        $this->cors = new CorsService($options);
    }

    public async function handle(
        Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<Response> {
        foreach (self::$skipCallbacks as $callback) {
            if ($callback($request)) return await $next($request);
        }
        if (!$this->hasMatchingPath($request)) return await $next($request);
        if ($this->cors->isPreflightRequest($request)) {
            $response = $this->cors->handlePreflightRequest($request);
            $this->cors->varyHeader($response, 'Access-Control-Request-Method');
            return $response;
        }
        $response = await $next($request);
        if ($request->method === 'OPTIONS')
            $this->cors->varyHeader($response, 'Access-Control-Request-Method');
        return $this->cors->addActualRequestHeaders($response, $request);
    }

    protected function hasMatchingPath(Request $request): bool {
        foreach ($this->getPathsByHost($request->host()) as $path) {
            if ($path !== '/') $path = Str\trim($path, '/');
            if ($request->fullUrlIs($path) || $request->is($path)) return true;
        }
        return false;
    }

    protected function getPathsByHost(string $host): vec<string> {
        return $this->pathsByHost[$host] ?? $this->paths;
    }

    public static function skipWhen(CorsSkipCallback $callback): void {
        self::$skipCallbacks[] = $callback;
    }

    public static function flushState(): void {
        self::$skipCallbacks = vec[];
    }
}
