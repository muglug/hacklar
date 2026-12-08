namespace Illuminate\Auth;

use type Illuminate\Http\Request;

/**
 * Laravel's AuthenticationException. The exception handler renders it as a
 * 401, or as a redirect to redirectTo() for browser requests.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Applications extend Laravel's exception. */
class AuthenticationException extends \Exception {
    protected static ?(function(Request): ?string) $redirectToCallback = null;

    public function __construct(
        string $message = 'Unauthenticated.',
        protected vec<string> $guards = vec[],
        protected ?string $redirectTo = null,
    ) {
        parent::__construct($message);
    }

    // The guards that were checked.
    public function guards(): vec<string> {
        return $this->guards;
    }

    // The path the user should be sent to.
    public function redirectTo(Request $request): ?string {
        if ($this->redirectTo is nonnull && $this->redirectTo !== '')
            return $this->redirectTo;
        $callback = static::$redirectToCallback;
        return $callback is nonnull ? $callback($request) : null;
    }

    // Specify the callback that should be used to generate the redirect
    // path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function redirectUsing(
        ?(function(Request): ?string) $redirectToCallback,
    ): void {
        static::$redirectToCallback = $redirectToCallback;
    }
}
