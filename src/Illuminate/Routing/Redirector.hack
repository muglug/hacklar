namespace Illuminate\Routing;

use namespace HH\Lib\{Dict, Str};
use type Illuminate\Http\{RedirectResponse, Request};

/**
 * Redirects for a request. Laravel's redirector holds the URL generator,
 * which holds the router; here route-based redirects need both passed in.
 * Laravel rebinds the redirector's request for each request; requests are
 * served concurrently here, so a redirector built without one (as the
 * container and the Redirect facade build it) reads the current request
 * when it redirects.
 * `to()` only accepts local targets, so `away()` is the way to leave the
 * application.
 */
final class Redirector {
    const string INTENDED = 'url.intended';
    const string LEGACY_INTENDED = 'auth.intended';

    public function __construct(
        private ?Request $request = null,
        private ?UrlGenerator $generator = null,
        private ?Router $router = null,
    ) {}

    // The request this redirector was built for, or the current request.
    private function request(): Request {
        $request =
            $this->request ?? \Illuminate\Pagination\PaginationState::request();
        invariant(
            $request is nonnull,
            'The redirector needs a request; none is being handled',
        );
        return $request;
    }

    public function getUrlGenerator(): UrlGenerator {
        $generator = $this->generator;
        invariant(
            $generator is nonnull,
            'Pass a URL generator to the redirector',
        );
        return $generator;
    }

    private function router(): Router {
        $router = $this->router;
        invariant($router is nonnull, 'Pass a router to the redirector');
        return $router;
    }

    // Redirects to the current path.
    public function refresh(
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->to(
            '/'.Str\trim_left($this->request()->path(), '/'),
            $status,
            $headers,
        );
    }

    // Redirects anywhere, including other hosts.
    public function away(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->createRedirect($path, $status, $headers);
    }

    public function secure(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->createRedirect(
            $this->getUrlGenerator()->secure($path),
            $status,
            $headers,
        );
    }

    public function route(
        string $route,
        dict<string, string> $parameters = dict[],
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->createRedirect(
            $this->getUrlGenerator()
                ->route($this->router(), $route, $parameters),
            $status,
            $headers,
        );
    }

    public function signedRoute(
        string $route,
        dict<string, string> $parameters = dict[],
        ?SignedUrlExpiration $expiration = null,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->createRedirect(
            $this->getUrlGenerator()
                ->signedRoute(
                    $this->router(),
                    $route,
                    $parameters,
                    $expiration,
                ),
            $status,
            $headers,
        );
    }

    public function temporarySignedRoute(
        string $route,
        SignedUrlExpiration $expiration,
        dict<string, string> $parameters = dict[],
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->createRedirect(
            $this->getUrlGenerator()->temporarySignedRoute(
                $this->router(),
                $route,
                $expiration,
                $parameters,
            ),
            $status,
            $headers,
        );
    }

    public function action(
        \Illuminate\Contracts\Routing\UrlControllerAction $action,
        dict<string, string> $parameters = dict[],
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->createRedirect(
            $this->getUrlGenerator()
                ->action($this->router(), $action, $parameters),
            $status,
            $headers,
        );
    }

    public function back(
        int $status = 302,
        dict<string, string> $headers = dict[],
        ?string $fallback = null,
    ): RedirectResponse {
        return $this->createRedirect(
            UrlGenerator::previous($this->request(), $fallback),
            $status,
            $headers,
        );
    }

    public function guest(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        $response = $this->to($path, $status, $headers);
        $request = $this->request();
        $intended = $request->method === 'GET' &&
            $request->route() is nonnull &&
            !$request->expectsJson()
            ? UrlGenerator::localTarget($request, $request->fullUrl())
            : UrlGenerator::previous($request);
        if ($intended is nonnull) $this->setIntendedUrl($intended);
        return $response;
    }

    public function intended(
        string $default = '/',
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        return $this->createRedirect(
            $this->pullIntendedUrl($default),
            $status,
            $headers,
        );
    }

    public function to(
        string $path,
        int $status = 302,
        dict<string, string> $headers = dict[],
    ): RedirectResponse {
        $destination = UrlGenerator::localTarget($this->request(), $path);
        invariant(
            $destination is nonnull,
            'Redirect destination must be local',
        );
        return $this->createRedirect($destination, $status, $headers);
    }

    protected function createRedirect(
        string $path,
        int $status,
        dict<string, string> $headers,
    ): RedirectResponse {
        $redirect = new RedirectResponse($path, $status, $headers);
        $session = $this->request()->session;
        if ($session is nonnull) $redirect->setSession($session);
        return $redirect->setRequest($this->request());
    }

    public function getIntendedUrl(): ?string {
        $session = $this->request()->session;
        if ($session is null) return null;
        $key = $session->exists(self::INTENDED)
            ? self::INTENDED
            : self::LEGACY_INTENDED;
        $url = $session->get($key);
        return $url is string
            ? UrlGenerator::localTarget($this->request(), $url)
            : null;
    }

    public function setIntendedUrl(string $url): this {
        $destination = UrlGenerator::localTarget($this->request(), $url);
        invariant($destination is nonnull, 'Intended URL must be local');
        $session = $this->request()->session;
        $session?->put(self::INTENDED, $destination);
        $session?->forget(self::LEGACY_INTENDED);
        return $this;
    }

    public function pullIntendedUrl(string $fallback): string {
        $destination = $this->getIntendedUrl();
        $this->request()
            ->session
            ?->forget(vec[self::INTENDED, self::LEGACY_INTENDED]);
        return $destination ??
            UrlGenerator::localTarget($this->request(), $fallback) ??
            '/';
    }
}
