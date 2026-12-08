namespace Illuminate\Routing;

use namespace HH\Lib\{Regex, Str};
use type Illuminate\Http\{RedirectResponse, Request};

/**
 * Laravel's RedirectController, which Router::redirect() routes to. Laravel
 * passes the destination and status as route defaults and builds the URL
 * through a throwaway route and the URL generator; here they are
 * arguments, and the destination's {parameters} are filled from the
 * matched route's parameters directly. A missing optional parameter is
 * dropped with the slash before it. It does not extend Laravel's base
 * Controller, whose instance-registered middleware is not ported, and
 * Hack cannot call an object's __invoke, so the action is redirect().
 */
final class RedirectController {
    public function redirect(
        Request $request,
        string $destination,
        int $status = 302,
    ): RedirectResponse {
        $parameters = $request->route()?->parameters() ?? dict[];
        $url = Regex\replace_with(
            $destination,
            re'#(/?)\{([A-Za-z0-9_]+)(\??)\}#',
            $match ==> {
                $value = $parameters[$match[2]] ?? null;
                if ($value is arraykey)
                    return $match[1].\rawurlencode((string)$value);
                return $match[3] === '?' ? '' : $match[0];
            },
        );
        if (!Str\starts_with($destination, '/') && Str\starts_with($url, '/'))
            $url = Str\slice($url, 1);
        return new RedirectResponse($url === '' ? '/' : $url, $status);
    }
}
