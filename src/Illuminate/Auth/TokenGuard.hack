namespace Illuminate\Auth;

use namespace HH\Lib\{Regex, SecureRandom, Str};
// A guard resolves a principal for one request. The resolver can use a custom
// credential store, including a service external to this application.
final class TokenGuard {
    private \Illuminate\Auth\RequestGuard $guard;

    public function __construct(
        (function(string): Awaitable<?string>) $resolve,
    ) {
        $this->guard = new \Illuminate\Auth\RequestGuard(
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
    ): \Illuminate\Auth\RequestGuard {
        return \Illuminate\Auth\RequestGuard::forUser(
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
        \Illuminate\Http\Request $request,
    ): ?string {
        $header = $request->header('Authorization') ?? '';
        return Regex\matches($header, re'/^Bearer [a-zA-Z0-9._~+\/-]+=*$/iD')
            ? Str\slice($header, 7)
            : null;
    }

    public function getTokenForRequest(
        \Illuminate\Http\Request $request,
    ): ?string {
        return self::credential($request);
    }

    public function id(\Illuminate\Http\Request $request): Awaitable<?string> {
        return $this->guard->id($request);
    }

    public function user(
        \Illuminate\Http\Request $request,
    ): Awaitable<?nonnull> {
        return $this->guard->user($request);
    }

    public function check(\Illuminate\Http\Request $request): Awaitable<bool> {
        return $this->guard->check($request);
    }

    public function guest(\Illuminate\Http\Request $request): Awaitable<bool> {
        return $this->guard->guest($request);
    }

    public function hasUser(\Illuminate\Http\Request $request): bool {
        return $this->guard->hasUser($request);
    }

    public function setUser(
        \Illuminate\Http\Request $request,
        string $principal,
        ?nonnull $user = null,
    ): this {
        $this->guard = $this->guard->setUser($request, $principal, $user);
        return $this;
    }

    public function forgetUser(\Illuminate\Http\Request $request): this {
        $this->guard = $this->guard->forgetUser($request);
        return $this;
    }

    public function handle(
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        return $this->guard->handle($request, $next);
    }
}
