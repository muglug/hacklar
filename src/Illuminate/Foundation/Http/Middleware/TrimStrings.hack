namespace Illuminate\Foundation\Http\Middleware;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

// Trims string input, except password fields and the configured keys.
// Applications extend it to set $except, as in Laravel.
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel applications subclass TrimStrings. */
class TrimStrings extends TransformsRequest {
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
        return self::trim($value);
    }

    // Laravel's Str::is: * matches anything, and nothing else is special.
    protected function shouldSkip(string $key, vec<string> $except): bool {
        return C\any(
            $except,
            $pattern ==> $pattern === $key ||
                \preg_match(
                    '#^'.
                    Str\replace(
                        \preg_quote($pattern, '#') as string,
                        '\\*',
                        '.*',
                    ).
                    '\z#su',
                    $key,
                ) ===
                    1,
        );
    }

    // Laravel's Str::trim: strips Unicode whitespace and invisible
    // characters, falling back to trim() for input that isn't UTF-8.
    private static function trim(string $value): string {
        // PHP's default trim() characters, written as regex escapes: HHVM
        // ends a pattern at a literal NUL byte.
        $whitespace = '[\s'.self::INVISIBLE_CHARACTERS.' \n\r\t\x0B\x00]';
        $trimmed = \preg_replace(
            '~^'.
            $whitespace.
            '+|'.
            $whitespace.
            '(?<!'.
            $whitespace.
            $whitespace.
            ')'.
            $whitespace.
            '*+$~u',
            '',
            $value,
        ) as ?string;
        return $trimmed ?? Str\trim($value);
    }

    // Laravel's Str::INVISIBLE_CHARACTERS.
    const string INVISIBLE_CHARACTERS =
        '\x{0009}\x{0020}\x{00A0}\x{00AD}\x{034F}\x{061C}\x{115F}\x{1160}\x{17B4}\x{17B5}\x{180E}\x{2000}\x{2001}\x{2002}\x{2003}\x{2004}\x{2005}\x{2006}\x{2007}\x{2008}\x{2009}\x{200A}\x{200B}\x{200C}\x{200D}\x{200E}\x{200F}\x{202F}\x{205F}\x{2060}\x{2061}\x{2062}\x{2063}\x{2064}\x{2065}\x{206A}\x{206B}\x{206C}\x{206D}\x{206E}\x{206F}\x{3000}\x{2800}\x{3164}\x{FEFF}\x{FFA0}\x{1D159}\x{1D173}\x{1D174}\x{1D175}\x{1D176}\x{1D177}\x{1D178}\x{1D179}\x{1D17A}\x{E0020}';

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
