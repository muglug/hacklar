namespace Illuminate\Http\Middleware;

use namespace HH\Lib\Str;
use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's ValidatePostSize. The request's Content-Length header stands
 * in for $_SERVER['CONTENT_LENGTH'].
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] The Foundation alias extends it, as in Laravel. */
class ValidatePostSize {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $max = $this->getPostMaxSize();
        $length = (int)($request->header('Content-Length') ?? '0');
        if ($max > 0 && $length > $max)
            throw new \Illuminate\Http\Exceptions\PostTooLargeException(
                'The POST data is too large.',
            );
        return await $next($request);
    }

    // The server's post_max_size in bytes.
    protected function getPostMaxSize(): int {
        $postMaxSize = (string)\ini_get('post_max_size');
        if (\is_numeric($postMaxSize)) return (int)$postMaxSize;
        $metric = Str\uppercase(Str\slice($postMaxSize, -1));
        $size = (int)$postMaxSize;
        switch ($metric) {
            case 'K':
                return $size * 1024;
            case 'M':
                return $size * 1048576;
            case 'G':
                return $size * 1073741824;
            default:
                return $size;
        }
    }
}
