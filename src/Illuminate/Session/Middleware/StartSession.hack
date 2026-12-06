namespace Illuminate\Session\Middleware;

use namespace HH\Lib\Str;
use type Illuminate\Http\Request;
use type Illuminate\Session\{SessionManager, Store};
use type Hacklar\SessionStore;

case type SessionSource = SessionStore | SessionManager;

final class StartSession {
    public function __construct(
        private SessionSource $store,
        private int $ttl,
    ) {}
    public async function handle(
        Request $request,
        \Hacklar\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $source = $this->store;
        $handler = $source is SessionManager ? $source->driver() : $source;
        $session = await Store::open($handler, $this->ttl, $request);
        $request->session = $session;
        $response = await $next($request);
        $this->storeCurrentUrl($request, $session);
        await $session->save($response, !$request->isPrecognitive());
        return $response;
    }

    protected function storeCurrentUrl(Request $request, Store $session): void {
        if (Str\uppercase($request->method) !== 'GET') return;
        $route = $request->route();
        if (
            $route is nonnull &&
            !$request->ajax() &&
            !$request->prefetch() &&
            !$request->isPrecognitive()
        ) {
            $session->setPreviousUrl($request->fullUrl());
            $session->setPreviousRoute($route->getName());
        }
    }
}
