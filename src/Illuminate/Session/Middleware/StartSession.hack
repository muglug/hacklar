namespace Illuminate\Session\Middleware;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Http\Cookie;
use type HackCompat\Session\SessionHandlerInterface;
use type Illuminate\Cache\Repository;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Session\{CookieSessionHandler, SessionManager, Store};
use type Illuminate\Support\Lottery;
use type Hacklar\SessionConfig;
use type HackCompat\{Handler};

// Laravel's middleware takes the session manager. A bare handler is also
// accepted here, for a session with the default cookie and settings.
case type SessionSource = SessionHandlerInterface | SessionManager;

final class StartSession {
    public function __construct(
        private SessionSource $store,
        private ?(function(?string): Repository) $cacheFactoryResolver = null,
    ) {}

    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $source = $this->store;
        $manager = $source is SessionManager ? $source : null;
        if (!$this->sessionConfigured()) return await $next($request);
        $route = $request->route();
        $duration = $route?->locksFor();
        if ($duration is null && !($manager?->shouldBlock() ?? false))
            return await $this->handleStatefulRequest($request, $next);

        if (
            $source is CookieSessionHandler ||
            $manager?->driver() is CookieSessionHandler
        )
            throw new \LogicException(
                'Session blocking requires server-side session storage',
            );
        $config = $manager?->getSessionConfig() ?? shape();
        $id = $request->cookies[$config['cookie'] ?? Store::COOKIE] ?? null;
        if ($id is null || !Store::acceptsCookieId($id))
            return await $this->handleStatefulRequest($request, $next);

        return await $this->handleRequestWhileBlocking(
            $request,
            $next,
            $this->cache($manager?->blockDriver()),
            'session:'.(\hash('sha256', $id) as string),
            $duration ?? $manager?->defaultRouteBlockLockSeconds() ?? 10,
            $route?->waitsFor() ??
                $manager?->defaultRouteBlockWaitSeconds() ??
                10,
        );
    }

    protected async function handleRequestWhileBlocking(
        Request $request,
        Handler $next,
        Repository $cache,
        string $key,
        int $duration,
        int $wait,
    ): Awaitable<Response> {
        return await $cache->lock($key, $duration)
            ->betweenBlockedAttemptsSleepFor(50)
            ->block(
                $wait,
                () ==> $this->handleStatefulRequest($request, $next),
            );
    }

    protected async function handleStatefulRequest(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        $session =
            await $this->startSession($request, $this->getSession($request));
        await $this->collectGarbage($session);
        $response = await $next($request);
        $this->storeCurrentUrl($request, $session);
        // Laravel adds the cookie before saving and lets the cookie jar
        // send the cookie handler's payload later; here the payload is
        // written by the save, so the cookies are added after it.
        await $this->saveSession($request, $response, $session);
        $this->addCookieToResponse($response, $session);
        return $response;
    }

    // Get the session implementation from the manager, with the ID the
    // request's cookie names. The manager builds a fresh Store for each
    // request.
    public function getSession(Request $request): Store {
        $source = $this->store;
        $session = $source is SessionManager
            ? $source->buildSession($source->driver())
            : new Store(Store::COOKIE, $source);
        $session->setId($request->cookies[$session->getName()] ?? null);
        return $session;
    }

    // Start the session for the given request and attach it.
    protected async function startSession(
        Request $request,
        Store $session,
    ): Awaitable<Store> {
        await $session->startForRequest($request);
        $request->session = $session;
        return $session;
    }

    // Add the session cookie, and the cookie handler's payload cookies, to
    // the application response.
    protected function addCookieToResponse(
        Response $response,
        Store $session,
    ): void {
        if (!$this->sessionIsPersistent()) return;
        $options = $this->config()['cookie_options'] ?? shape();
        $make = (string $name, ?string $value, int $expires) ==> new Cookie(
            $name,
            $value,
            $expires,
            $options['path'] ?? '/',
            $options['domain'] ?? null,
            $options['secure'] ?? null,
            $options['http_only'] ?? true,
            false,
            Shapes::keyExists($options, 'same_site')
                ? $options['same_site']
                : Cookie::SAMESITE_LAX,
            $options['partitioned'] ?? false,
        );
        $cookie = $make(
            $session->getName(),
            $session->getId(),
            $this->getCookieExpirationDate() ?? 0,
        );
        $handler = $session->getHandler();
        $payloads = $handler is CookieSessionHandler
            ? $handler->takeCookies($make)
            : vec[];
        $response->withCookies(Vec\concat(vec[$cookie], $payloads));
        $response->headers['Cache-Control'] = 'private, no-store';
    }

    // Save the session data to storage. A precognitive request keeps the
    // stored session as it was. An Inertia external redirect keeps the
    // flashed data for the page it loads, as Inertia's middleware does.
    protected async function saveSession(
        Request $request,
        Response $response,
        Store $session,
    ): Awaitable<void> {
        if ($request->isPrecognitive()) return;
        if (
            $response->status === 409 &&
            ($response->headers['X-Inertia-Location'] ?? null) is nonnull
        ) $session->reflash();
        await $session->save();
    }

    protected function cache(?string $driver): Repository {
        $resolve = $this->cacheFactoryResolver;
        if ($resolve is null)
            throw
                new \LogicException('Session blocking requires a cache store');
        return $resolve($driver);
    }

    protected function getSessionLifetimeInSeconds(): int {
        return ($this->config()['lifetime'] ?? 120) * 60;
    }

    // The cookie's Expires timestamp, or null for a browser-session cookie.
    // The time is the container's Hacklar\Clock, when one is bound, where
    // Laravel reads Carbon's (testable) now.
    protected function getCookieExpirationDate(): ?int {
        if ($this->config()['expire_on_close'] ?? true) return null;
        $source = $this->store;
        $container = $source is SessionManager ? $source->getContainer() : null;
        $now = $container is nonnull && $container->bound<\Hacklar\Clock>()
            ? $container->get<\Hacklar\Clock>()->timestamp()
            : \time();
        return $now + $this->getSessionLifetimeInSeconds();
    }

    // Determine if the configured session driver is persistent. A bare
    // handler always is.
    protected function sessionIsPersistent(): bool {
        return $this->sessionConfigured();
    }

    protected function sessionConfigured(): bool {
        $source = $this->store;
        return !($source is SessionManager) ||
            $source->getDefaultDriver() is nonnull;
    }

    private function config(): SessionConfig {
        $source = $this->store;
        return
            $source is SessionManager ? $source->getSessionConfig() : shape();
    }

    // Remove the garbage from the session if necessary.
    protected async function collectGarbage(Store $session): Awaitable<void> {
        if ($this->configHitsLottery($this->config()))
            await $session->getHandler()
                ->gc($this->getSessionLifetimeInSeconds());
    }

    protected function configHitsLottery(SessionConfig $config): bool {
        $lottery = $config['lottery'] ?? null;
        if ($lottery is null) return false;
        list($wins, $outcomes) = $lottery;
        return Lottery::odds($wins, $outcomes)->wins();
    }

    protected function storeCurrentUrl(Request $request, Store $session): void {
        if (Str\uppercase($request->method) !== 'GET') return;
        $route = $request->route();
        if (
            $route is nonnull &&
            !$request->ajax() &&
            !$request->prefetch() &&
            !$request->isPrecognitive()
        ) {
            $session->setPreviousUrl($request->fullUrl());
            $session->setPreviousRoute($route->getName());
        }
    }
}
