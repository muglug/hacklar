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
        $identity = await ($this->identify)($request);
        $principal =
            $identity is string ? $identity : ($identity['principal'] ?? '');
        if ($principal === '') {
            $response = \Illuminate\Http\Response::json(
                shape('message' => 'Authentication required'),
                401,
            );
            if ($this->challenge is nonnull)
                $response->headers['WWW-Authenticate'] = $this->challenge;
            return $response;
        }
        if ($identity is string) $request->principal = $principal;
        else $request->setRequestUser($principal, $identity['user'] ?? null);
        return await $next($request);
    }
}
