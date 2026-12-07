namespace Hacklar\Auth;
final class SessionGuard<<<__Enforceable>> reify TUser as nonnull> {
    private string $memo;

    public function __construct(
        private \Hacklar\BrowserAuth $auth,
        private (function(string): Awaitable<?TUser>) $findUser,
        private ?string $login = '/login',
    ) {
        $this->memo = 'auth.session.'.\Hacklar\Identifiers::uuid4();
    }

    public function user(\Hacklar\Http\Request $request): Awaitable<?TUser> {
        $version = $request->sessionAuthVersion();
        return $request->context->once<?TUser>(
            $this->memo.':'.(string)$version,
            async () ==> {
                $identity = await $this->auth->sessionIdentity($request);
                if ($identity is null) return null;
                $user = await ($this->findUser)($identity['principal']);
                if (
                    $user is null || $request->sessionAuthVersion() !== $version
                )
                    return null;
                $request->setSessionUser($identity, $user);
                return $user;
            },
        );
    }

    public async function authenticate(
        \Hacklar\Http\Request $request,
        \Hacklar\Handler $next,
    ): Awaitable<\Hacklar\Http\Response> {
        if ((await $this->user($request)) is null)
            return
                \Hacklar\BrowserAuth::unauthenticated($request, $this->login);
        return await $next($request);
    }

    public async function requireUser(
        \Hacklar\Http\Request $request,
    ): Awaitable<TUser> {
        $user = await $this->user($request);
        if ($user is null)
            throw new \Hacklar\HttpError(401, 'Authentication required');
        return $user;
    }

    public async function guest(
        \Hacklar\Http\Request $request,
        \Hacklar\Handler $next,
        string $destination,
    ): Awaitable<\Hacklar\Http\Response> {
        $user = await $this->user($request);
        return await $this->auth
            ->guest($request, $next, $destination, $user is nonnull);
    }
}
