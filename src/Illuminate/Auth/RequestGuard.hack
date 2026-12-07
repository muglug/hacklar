namespace Illuminate\Auth;
final class RequestGuard {
    public function __construct(
        private (function(
            \Illuminate\Http\Request,
        ): Awaitable<?\Hacklar\RequestIdentity>) $identify,
        private ?string $challenge = null,
    ) {}

    public static function forUser<TUser as nonnull>(
        (function(\Illuminate\Http\Request): Awaitable<?TUser>) $findUser,
        (function(TUser): string) $principal,
        ?string $challenge = null,
    ): \Illuminate\Auth\RequestGuard {
        return new \Illuminate\Auth\RequestGuard(
            async $request ==> {
                $user = await $findUser($request);
                return $user is null
                    ? null
                    : shape('principal' => $principal($user), 'user' => $user);
            },
            $challenge,
        );
    }

    public async function handle(
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        if (await $this->check($request)) return await $next($request);
        $response = \Illuminate\Http\Response::json(
            shape('message' => 'Authentication required'),
            401,
        );
        if ($this->challenge is nonnull)
            $response->headers['WWW-Authenticate'] = $this->challenge;
        return $response;
    }

    // Resolves and records the request's principal. Each call asks this
    // guard's resolver again, so a principal another guard recorded never
    // satisfies it.
    public async function id(
        \Illuminate\Http\Request $request,
    ): Awaitable<?string> {
        $identity = await ($this->identify)($request);
        $principal =
            $identity is string ? $identity : ($identity['principal'] ?? '');
        if ($principal === '') return null;
        if ($identity is string) $request->principal = $principal;
        else $request->setRequestUser($principal, $identity['user'] ?? null);
        return $principal;
    }

    public async function user(
        \Illuminate\Http\Request $request,
    ): Awaitable<?nonnull> {
        await $this->id($request);
        return $request->user<nonnull>();
    }

    public async function check(
        \Illuminate\Http\Request $request,
    ): Awaitable<bool> {
        return (await $this->id($request)) is nonnull;
    }

    public async function guest(
        \Illuminate\Http\Request $request,
    ): Awaitable<bool> {
        return !(await $this->check($request));
    }

    // Whether any guard has recorded a principal, without resolving one.
    public function hasUser(\Illuminate\Http\Request $request): bool {
        return $request->principal is nonnull;
    }

    public function setUser(
        \Illuminate\Http\Request $request,
        string $principal,
        ?nonnull $user = null,
    ): this {
        $request->setRequestUser($principal, $user);
        return $this;
    }

    public function forgetUser(\Illuminate\Http\Request $request): this {
        $request->clearSessionUser();
        return $this;
    }
}
