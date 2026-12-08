namespace Illuminate\Http\Middleware;

use namespace HH\Lib\{C, Dict, Str, Vec};
use type HackCompat\{Handler, Middleware};
use type Illuminate\Foundation\Vite;
use type Illuminate\Http\{Request, Response};

/**
 * Laravel's AddLinkHeadersForPreloadedAssets. Laravel reads the Vite
 * facade; here the middleware is constructed with the Vite instance. Each
 * asset's attributes are written as name="value". Laravel's static using()
 * returns a middleware string; here it is an instance method returning the
 * middleware closure.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class AddLinkHeadersForPreloadedAssets {
    public function __construct(private Vite $vite) {}

    public function using(int $limit): Middleware {
        return (Request $request, Handler $next) ==>
            $this->handle($request, $next, $limit);
    }

    public async function handle(
        Request $request,
        Handler $next,
        ?int $limit = null,
    ): Awaitable<Response> {
        $response = await $next($request);
        $assets = $this->vite->preloadedAssets();
        if (!C\is_empty($assets)) {
            if ($limit is nonnull && $limit > 0)
                $assets = Dict\take($assets, $limit);
            $links = vec[];
            foreach ($assets as $url => $attributes)
                $links[] = '<'.
                    $url.
                    '>; '.
                    Str\join(
                        Vec\map_with_key(
                            $attributes,
                            ($name, $value) ==> $name.'="'.$value.'"',
                        ),
                        '; ',
                    );
            $response->header('Link', Str\join($links, ', '), false);
        }
        return $response;
    }
}
