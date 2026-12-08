namespace Illuminate\Http\Middleware;

use namespace HH\Lib\{C, Str};
use type HackCompat\Handler;
use type Illuminate\Http\{Request, Response};

// Asks for JSON when the request's Accept header is missing or accepts
// anything, keeping the original as X-Original-Accept.
final class PrefersJsonResponses {
    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $accept = $request->header('Accept');
        if ($this->acceptHeaderIsBroad($accept)) {
            if ($accept is nonnull)
                $request->headers['x-original-accept'] = $accept;
            $request->headers['accept'] = 'application/json';
        }
        return await $next($request);
    }

    // Whether the Accept header is missing or only accepts anything.
    protected function acceptHeaderIsBroad(?string $accept): bool {
        if ($accept is null || Str\trim($accept) === '') return true;
        foreach (Str\split($accept, ',') as $value) {
            $value = Str\lowercase(Str\trim($value));
            if ($value === '') continue;
            $pos = Str\search($value, ';');
            if ($pos is nonnull) $value = Str\trim(Str\slice($value, 0, $pos));
            if (!C\contains(vec['*/*', 'application/*'], $value)) return false;
        }
        return true;
    }
}
