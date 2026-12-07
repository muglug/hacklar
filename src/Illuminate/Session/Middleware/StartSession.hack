namespace Illuminate\Session\Middleware;

use namespace HH\Lib\Str;
use type Illuminate\Cache\Lock;
use type Illuminate\Contracts\Encryption\Encrypter;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Session\{CookieSessionHandler, SessionManager, Store};
use type Illuminate\Support\Lottery;
use type Hacklar\{
    CookieOptions,
    LockBackend,
    SessionConfig,
    SessionGarbageCollector,
    SessionSerialization,
    SessionStore,
};
use type HackCompat\{Handler};

case type SessionSource = SessionStore | SessionManager;

final class StartSession {
    public function __construct(
        private SessionSource $store,
        private int $ttl,
        private ?(function(?string): LockBackend) $cacheFactoryResolver = null,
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
        LockBackend $backend,
        string $key,
        int $duration,
        int $wait,
    ): Awaitable<Response> {
        return await (new Lock($backend, $key, $duration))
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
            $this->startSession($request, await $this->getSession($request));
        await $this->collectGarbage($session->getHandler(), $this->config());
        $response = await $next($request);
        $this->storeCurrentUrl($request, $session);
        await $this->saveSession($request, $response, $session);
        return $response;
    }

    // Opens the session the request's cookie names, reading its data.
    public async function getSession(Request $request): Awaitable<Store> {
        $source = $this->store;
        $handler = $source is SessionManager ? $source->driver() : $source;
        $config = $this->config();
        $encrypter = $source is SessionManager &&
            !($handler is CookieSessionHandler) &&
            ($config['encrypt'] ?? false)
            ? $source->getContainer()->get<Encrypter>()
            : null;
        return await Store::open(
            $handler,
            $this->ttl,
            $request,
            $config['cookie'] ?? Store::COOKIE,
            $config['serialization'] ?? SessionSerialization::PHP,
            $encrypter,
        );
    }

    protected function startSession(Request $request, Store $session): Store {
        $request->session = $session;
        return $session;
    }

    // Laravel adds the cookie in addCookieToResponse before saving; here
    // Store::save writes the data and the cookie together, so the cookie
    // handler's payload cookies come out in the same step.
    protected function saveSession(
        Request $request,
        Response $response,
        Store $session,
    ): Awaitable<void> {
        return $session->save(
            $response,
            !$request->isPrecognitive(),
            $this->cookieOptions($this->config()),
        );
    }

    protected function cache(?string $driver): LockBackend {
        $resolve = $this->cacheFactoryResolver;
        if ($resolve is null)
            throw new \LogicException(
                'Session blocking requires a cache lock backend',
            );
        return $resolve($driver);
    }

    protected function getSessionLifetimeInSeconds(): int {
        return $this->ttl;
    }

    // The cookie's Expires timestamp, or null for a browser-session cookie.
    protected function getCookieExpirationDate(): ?int {
        return ($this->config()['expire_on_close'] ?? true)
            ? null
            : \time() + $this->getSessionLifetimeInSeconds();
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

    protected async function collectGarbage(
        SessionStore $handler,
        SessionConfig $config,
    ): Awaitable<void> {
        if (
            !$this->configHitsLottery($config) ||
            !($handler is SessionGarbageCollector)
        )
            return;
        $removed = $handler->gc($this->getSessionLifetimeInSeconds());
        if ($removed is Awaitable<_>) await $removed;
    }

    protected function configHitsLottery(SessionConfig $config): bool {
        $lottery = $config['lottery'] ?? null;
        if ($lottery is null) return false;
        list($wins, $outcomes) = $lottery;
        return Lottery::odds($wins, $outcomes)->wins();
    }

    private function cookieOptions(SessionConfig $config): CookieOptions {
        $options = $config['cookie_options'] ?? shape();
        $expires = $this->getCookieExpirationDate();
        if ($expires is nonnull) {
            $options['max_age'] ??= $this->getSessionLifetimeInSeconds();
            $options['expires'] ??= $expires;
        }
        return $options;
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
