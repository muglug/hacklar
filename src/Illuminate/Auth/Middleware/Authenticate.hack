namespace Illuminate\Auth\Middleware;

use type Hacklar\{BrowserAuth};
use type HackCompat\{Handler};
use type Illuminate\Contracts\Auth\Factory;
use type Illuminate\Http\{Request, Response};

final class Authenticate<TUser as nonnull> {
    public function __construct(
        private Factory<TUser> $auth,
        private ?(function(Request): ?string) $redirectTo = null,
    ) {}

    public async function handle(
        Request $request,
        Handler $next,
        string ...$guards
    ): Awaitable<Response> {
        $names = $guards === vec[] ? vec[null] : $guards;
        foreach ($names as $name) {
            if (await $this->auth->guard($name, $request)->check($request)) {
                $this->auth->shouldUse($request, $name);
                return await $next($request);
            }
        }
        $redirect = $this->redirectTo;
        return BrowserAuth::unauthenticated(
            $request,
            $redirect is nonnull && !$request->expectsJson()
                ? $redirect($request)
                : null,
        );
    }
}
