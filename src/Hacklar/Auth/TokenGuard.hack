namespace Hacklar\Auth;

use namespace HH\Lib\{Regex, SecureRandom, Str};
// A guard resolves a principal for one request. The resolver can use a custom
// credential store, including a service external to this application.
final class TokenGuard {
    private \Hacklar\Auth\RequestGuard $guard;

    public function __construct(
        (function(string): Awaitable<?string>) $resolve,
    ) {
        $this->guard = new \Hacklar\Auth\RequestGuard(
            async $request ==> {
                $token = self::credential($request);
                if ($token is null) return null;
                return await $resolve($token);
            },
            'Bearer',
        );
    }

    public static function forUser<TUser as nonnull>(
        (function(string): Awaitable<?TUser>) $resolve,
        (function(TUser): string) $principal,
    ): \Hacklar\Auth\RequestGuard {
        return \Hacklar\Auth\RequestGuard::forUser(
            async $request ==> {
                $token = self::credential($request);
                if ($token is null) return null;
                return await $resolve($token);
            },
            $principal,
            'Bearer',
        );
    }

    private static function credential(
        \Hacklar\Http\Request $request,
    ): ?string {
        $header = $request->header('Authorization') ?? '';
        return Regex\matches($header, re'/^Bearer [a-zA-Z0-9._~+\/-]+=*$/iD')
            ? Str\slice($header, 7)
            : null;
    }

    public function handle(
        \Hacklar\Http\Request $request,
        \Hacklar\Handler $next,
    ): Awaitable<\Hacklar\Http\Response> {
        return $this->guard->handle($request, $next);
    }
}
