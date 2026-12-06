namespace Illuminate\Session\Middleware;

use namespace HH\Lib\{C, Dict, Regex, SecureRandom};
final class StartSession {
    public function __construct(
        private \Lara\SessionStore $store,
        private int $ttl,
    ) {}
    public async function handle(
        \Illuminate\Http\Request $request,
        \Lara\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $session = await \Illuminate\Session\Store::open(
            $this->store,
            $this->ttl,
            $request,
        );
        $request->session = $session;
        $response = await $next($request);
        await $session->save($response);
        return $response;
    }
}
