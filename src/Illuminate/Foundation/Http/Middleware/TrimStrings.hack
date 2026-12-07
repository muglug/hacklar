namespace Illuminate\Foundation\Http\Middleware;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

// Trims string input, except password fields and the configured keys.
final class TrimStrings extends TransformsRequest {
    protected vec<string> $except =
        vec['current_password', 'password', 'password_confirmation'];
    private static vec<string> $neverTrim = vec[];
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
        if (!($value is string)) return $value;
        if (
            $this->shouldSkip($key, Vec\concat($this->except, self::$neverTrim))
        )
            return $value;
        return Str\trim($value, " \t\n\r\0\x0B\u{00A0}\u{FEFF}");
    }

    protected function shouldSkip(string $key, vec<string> $except): bool {
        return C\any($except, $pattern ==> \fnmatch($pattern, $key));
    }

    public static function except(vec<string> $attributes): void {
        self::$neverTrim =
            Vec\unique(Vec\concat(self::$neverTrim, $attributes));
    }

    public static function skipWhen(RequestSkipCallback $callback): void {
        self::$skipCallbacks[] = $callback;
    }

    public static function flushState(): void {
        self::$neverTrim = vec[];
        self::$skipCallbacks = vec[];
    }
}
