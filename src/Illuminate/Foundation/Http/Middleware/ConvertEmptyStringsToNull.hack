namespace Illuminate\Foundation\Http\Middleware;

use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

// Replaces empty string input with null.
final class ConvertEmptyStringsToNull extends TransformsRequest {
    private static vec<RequestSkipCallback> $skipCallbacks = vec[];

    <<__Override>>
    public function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        foreach (self::$skipCallbacks as $callback)
            if ($callback($request)) return $next($request);
        return parent::handle($request, $next);
    }

    <<__Override>>
    protected function transform(string $key, mixed $value): mixed {
        return $value === '' ? null : $value;
    }

    public static function skipWhen(RequestSkipCallback $callback): void {
        self::$skipCallbacks[] = $callback;
    }

    public static function flushState(): void {
        self::$skipCallbacks = vec[];
    }
}
