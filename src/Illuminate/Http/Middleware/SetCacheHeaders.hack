namespace Illuminate\Http\Middleware;

use namespace HH\Lib\{C, Str};
use type HackCompat\{Handler, Middleware};
use type Illuminate\Http\{Request, Response};

// Cache options: "max_age=120;etag", or a list mixing "name=value"
// strings with name => value pairs, where true keeps the bare name.
case type SetCacheHeadersOptions = string | dict<arraykey, mixed>;

/**
 * Laravel's SetCacheHeaders. Laravel's static using() returns a middleware
 * string; here it returns the middleware closure for the options, and
 * signature() returns Laravel's option string. Symfony's
 * BinaryFileResponse and StreamedResponse are the streamed responses here.
 * A numeric last_modified is a Unix timestamp; any other is parsed in the
 * default timezone, as Carbon::parse() does. HHVM has no xxh128, so a
 * generated ETag is the content's MD5 hash.
 */
final class SetCacheHeaders {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function using(SetCacheHeadersOptions $options): Middleware {
        $middleware = new SetCacheHeaders();
        $signature = self::signature($options);
        return (Request $request, Handler $next) ==>
            $middleware->handle($request, $next, $signature);
    }

    // The option string Laravel's using() appends to the class name.
    public static function signature(SetCacheHeadersOptions $options): string {
        if ($options is string) return $options;
        $parts = vec[];
        foreach ($options as $key => $value) {
            if ($value is bool) {
                if ($value) $parts[] = (string)$key;
                continue;
            }
            $part = $key is int
                ? (string)($value as arraykey)
                : $key.'='.(string)($value as arraykey);
            if ($part !== '')
                $parts[] = Str\ends_with($part, ';') ? $part : $part.';';
        }
        return Str\trim_right(Str\join($parts, ''), ';');
    }

    public async function handle(
        Request $request,
        Handler $next,
        SetCacheHeadersOptions $options = dict[],
    ): Awaitable<Response> {
        $response = await $next($request);
        if (
            !C\contains(keyset['GET', 'HEAD'], $request->method) ||
            (
                $response->getContent() === '' &&
                $request->method !== 'HEAD' &&
                !$response->isStreamed()
            )
        ) return $response;
        $parsed = $options is string
            ? ($options === '' ? dict[] : $this->parseOptions($options))
            : self::normalize($options);
        if (!$response->isSuccessful()) return $response;
        if (($parsed['etag'] ?? null) === true) {
            $content = $response->getContent();
            $parsed['etag'] = $response->getEtag() ??
                ($content !== '' ? (string)\md5($content) : null);
        }
        $modified = $parsed['last_modified'] ?? null;
        if ($modified is nonnull) {
            $value = (string)($modified as arraykey);
            $parsed['last_modified'] = \is_numeric($value)
                ? new \DateTimeImmutable('@'.(string)(int)$value)
                : new \DateTimeImmutable($value);
        }
        $response->setCache($parsed);
        $response->isNotModified($request);
        return $response;
    }

    // Parse the given header options.
    protected function parseOptions(string $options): dict<string, mixed> {
        $parsed = dict[];
        foreach (Str\split(Str\trim_right($options, ';'), ';') as $option) {
            $data = Str\split($option, '=', 2);
            $parsed[$data[0]] = $data[1] ?? true;
        }
        return $parsed;
    }

    private static function normalize(
        dict<arraykey, mixed> $options,
    ): dict<string, mixed> {
        $parsed = dict[];
        foreach ($options as $key => $value) {
            if ($key is int) {
                $data = Str\split((string)($value as arraykey), '=', 2);
                $parsed[$data[0]] = $data[1] ?? true;
            } else {
                $parsed[$key] = $value;
            }
        }
        return $parsed;
    }
}
