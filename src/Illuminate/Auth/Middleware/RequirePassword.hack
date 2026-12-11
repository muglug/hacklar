namespace Illuminate\Auth\Middleware;

use type HackCompat\{Handler, Middleware};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Routing\{Router, UrlGenerator};

/**
 * Laravel's RequirePassword. The confirmation route is resolved through
 * the router and URL generator, and the guest redirect remembers the
 * intended URL as Laravel's redirectGuest() does. The time comes from a
 * Hacklar\Clock in place of the Date facade. A request without a session
 * has never confirmed its password. Laravel's static using() returns a
 * middleware string; here it is an instance method returning the
 * middleware closure.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class RequirePassword {
    private int $passwordTimeout;
    private \Hacklar\Clock $clock;

    public function __construct(
        private Router $router,
        private UrlGenerator $urlGenerator,
        ?int $passwordTimeout = null,
        ?\Hacklar\Clock $clock = null,
    ) {
        $this->passwordTimeout =
            $passwordTimeout is null || $passwordTimeout === 0
                ? 10800
                : $passwordTimeout;
        $this->clock = $clock ?? new \Hacklar\Clock();
    }

    public function using(
        ?string $redirectToRoute = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $passwordTimeoutSeconds = null,
    ): Middleware {
        return (Request $request, Handler $next) ==> $this->handle(
            $request,
            $next,
            $redirectToRoute,
            $passwordTimeoutSeconds,
        );
    }

    public async function handle(
        Request $request,
        Handler $next,
        ?string $redirectToRoute = null,
        ?int $passwordTimeoutSeconds = null,
    ): Awaitable<Response> {
        if ($this->shouldConfirmPassword($request, $passwordTimeoutSeconds)) {
            if ($request->expectsJson())
                return Response::json(
                    dict['message' => 'Password confirmation required.'],
                    423,
                );
            return \Hacklar\BrowserAuth::redirect(
                $request,
                $this->urlGenerator->route(
                    $this->router,
                    $redirectToRoute is null || $redirectToRoute === ''
                        ? 'password.confirm'
                        : $redirectToRoute,
                    dict[],
                    false,
                ),
                true,
            );
        }
        return await $next($request);
    }

    // Whether the confirmation timeout has expired.
    protected function shouldConfirmPassword(
        Request $request,
        ?int $passwordTimeoutSeconds = null,
    ): bool {
        $confirmed = $request->hasSession()
            ? $request->session()->get('auth.password_confirmed_at', 0)
            : 0;
        $confirmedAt = $this->clock->timestamp() -
            ($confirmed is int ? $confirmed : (int)($confirmed as ?arraykey));
        return
            $confirmedAt > ($passwordTimeoutSeconds ?? $this->passwordTimeout);
    }
}
