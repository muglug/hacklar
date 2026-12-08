namespace Illuminate\Auth;

use namespace HH\Lib\{Regex, SecureRandom, Str};
/**
 * Laravel's TokenGuard: a bearer token resolves the request's principal.
 * The resolver can use a custom credential store, including a service
 * external to this application, so there is no user provider to get or
 * set; the request is a parameter of each call, so setRequest() is not
 * ported. AuthManager's token driver reads Laravel's input and storage
 * keys through a user provider.
 */
final class TokenGuard {
    private \Illuminate\Auth\RequestGuard $guard;

    public function __construct(
        private (function(string): Awaitable<?string>) $resolve,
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

    // Get the currently authenticated user or throw an exception.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function authenticate(
        \Illuminate\Http\Request $request,
    ): Awaitable<nonnull> {
        return $this->guard->authenticate($request);
    }

    // Validate a user's credentials: whether the api_token resolves.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function validate(
        dict<string, string> $credentials = dict[],
    ): Awaitable<bool> {
        $token = $credentials['api_token'] ?? '';
        if ($token === '') return false;
        return (await ($this->resolve)($token)) is nonnull;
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
