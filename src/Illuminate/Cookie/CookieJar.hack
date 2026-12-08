namespace Illuminate\Cookie;

use namespace HH\Lib\{C, Vec};
use type HackCompat\Http\Cookie;

/**
 * Makes cookies with the jar's default scope and holds the cookies queued
 * for AddQueuedCookiesToResponse.
 */
final class CookieJar implements \Illuminate\Contracts\Cookie\QueueingFactory {
    use \Illuminate\Support\InteractsWithTime;

    protected string $path = '/';
    protected ?string $domain = null;
    protected ?bool $secure = null;
    protected ?string $sameSite = Cookie::SAMESITE_LAX;
    // Cookies by name, then path.
    protected dict<string, dict<string, Cookie>> $queued = dict[];

    public function make(
        string $name,
        ?string $value,
        int $minutes = 0,
        ?string $path = null,
        ?string $domain = null,
        ?bool $secure = null,
        bool $httpOnly = true,
        bool $raw = false,
        ?string $sameSite = null,
    ): Cookie {
        list($path, $domain, $secure, $sameSite) =
            $this->getPathAndDomain($path, $domain, $secure, $sameSite);
        $time = $minutes === 0 ? 0 : $this->availableAt($minutes * 60);
        return new Cookie(
            $name,
            $value,
            $time,
            $path,
            $domain,
            $secure,
            $httpOnly,
            $raw,
            $sameSite,
        );
    }

    // A cookie that lasts "forever" (400 days).
    public function forever(
        string $name,
        string $value,
        ?string $path = null,
        ?string $domain = null,
        ?bool $secure = null,
        bool $httpOnly = true,
        bool $raw = false,
        ?string $sameSite = null,
    ): Cookie {
        return $this->make(
            $name,
            $value,
            576000,
            $path,
            $domain,
            $secure,
            $httpOnly,
            $raw,
            $sameSite,
        );
    }

    public function forget(
        string $name,
        ?string $path = null,
        ?string $domain = null,
    ): Cookie {
        return $this->make($name, null, -2628000, $path, $domain);
    }

    public function hasQueued(string $key, ?string $path = null): bool {
        return $this->queued($key, null, $path) is nonnull;
    }

    // The default is a callback, which runs only when no cookie matches.
    public function queued<T super Cookie>(
        string $key,
        ?(function(): T) $default = null,
        ?string $path = null,
    ): ?T {
        $queued = $this->queued[$key] ?? null;
        if ($queued is null) return $default is null ? null : $default();
        if ($path is null) {
            $last = C\last($queued);
            if ($last is nonnull) return $last;
        } else if (C\contains_key($queued, $path)) {
            return $queued[$path];
        }
        return $default is null ? null : $default();
    }

    public function queue(Cookie $cookie): void {
        $name = $cookie->getName();
        $this->queued[$name] ??= dict[];
        $this->queued[$name][$cookie->getPath()] = $cookie;
    }

    public function expire(
        string $name,
        ?string $path = null,
        ?string $domain = null,
    ): void {
        $this->queue($this->forget($name, $path, $domain));
    }

    public function unqueue(string $name, ?string $path = null): void {
        if ($path is null) {
            unset($this->queued[$name]);
            return;
        }
        if (!C\contains_key($this->queued, $name)) return;
        unset($this->queued[$name][$path]);
        if (C\is_empty($this->queued[$name])) unset($this->queued[$name]);
    }

    // The given scope, with the jar's defaults for what it leaves out.
    protected function getPathAndDomain(
        ?string $path,
        ?string $domain,
        ?bool $secure = null,
        ?string $sameSite = null,
    ): (string, ?string, ?bool, ?string) {
        return tuple(
            $path is null || $path === '' ? $this->path : $path,
            $domain is null || $domain === '' ? $this->domain : $domain,
            $secure ?? $this->secure,
            $sameSite is null || $sameSite === '' ? $this->sameSite : $sameSite,
        );
    }

    public function setDefaultPathAndDomain(
        string $path,
        ?string $domain,
        ?bool $secure = false,
        ?string $sameSite = null,
    ): this {
        $this->path = $path;
        $this->domain = $domain;
        $this->secure = $secure;
        $this->sameSite = $sameSite;
        return $this;
    }

    public function getQueuedCookies(): vec<Cookie> {
        return Vec\flatten(Vec\map($this->queued, $paths ==> vec($paths)));
    }

    public function flushQueuedCookies(): this {
        $this->queued = dict[];
        return $this;
    }
}
