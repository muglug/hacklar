namespace Illuminate\Session\Middleware;

use type Illuminate\Session\SessionManager;
use type Lara\SessionStore;

case type SessionSource = SessionStore | SessionManager;

final class StartSession {
    public function __construct(
        private SessionSource $store,
        private int $ttl,
    ) {}
    public async function handle(
        \Illuminate\Http\Request $request,
        \Lara\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $source = $this->store;
        $handler = $source is SessionManager ? $source->driver() : $source;
        $session = await \Illuminate\Session\Store::open(
            $handler,
            $this->ttl,
            $request,
        );
        $request->session = $session;
        $response = await $next($request);
        await $session->save($response);
        return $response;
    }
}
