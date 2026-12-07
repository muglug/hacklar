namespace Illuminate\Session\Middleware;

use namespace HH\Lib\Str;
use type Illuminate\Contracts\Encryption\Encrypter;
use type Illuminate\Http\Request;
use type Illuminate\Session\{SessionManager, Store};
use type Hacklar\{SessionSerialization, SessionStore};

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
        $config =
            $source is SessionManager ? $source->getSessionConfig() : shape();
        $encrypter = $source is SessionManager && ($config['encrypt'] ?? false)
            ? $source->getContainer()->get<Encrypter>()
            : null;
        $session = await Store::open(
            $handler,
            $this->ttl,
            $request,
            $config['cookie'] ?? Store::COOKIE,
            $config['serialization'] ?? SessionSerialization::PHP,
            $encrypter,
        );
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
