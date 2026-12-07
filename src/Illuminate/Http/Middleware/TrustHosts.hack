namespace Illuminate\Http\Middleware;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Handler;
use type Illuminate\Foundation\Application;
use type Illuminate\Http\{Request, Response};

case type TrustedHosts = vec<string> | (function(): vec<string>);

// Rejects requests whose Host header matches none of the trusted host
// patterns (regular expressions, as Symfony's trusted hosts are), outside
// the local and testing environments.
final class TrustHosts {
    private static ?TrustedHosts $alwaysTrust = null;
    private static ?bool $subdomains = null;

    // $appUrl defaults to APP_URL, Laravel's app.url.
    public function __construct(
        protected Application $app,
        private ?string $appUrl = null,
    ) {}

    public function hosts(): vec<?string> {
        $always = self::$alwaysTrust;
        if ($always is null)
            return vec[
                self::$subdomains === false
                    ? $this->applicationUrlWithoutSubdomains()
                    : $this->allSubdomainsOfApplicationUrl(),
            ];
        $hosts = Vec\map($always is vec<_> ? $always : $always(), $h ==> $h);
        if (self::$subdomains ?? false)
            $hosts[] = $this->allSubdomainsOfApplicationUrl();
        return $hosts;
    }

    public async function handle(
        Request $request,
        Handler $next,
    ): Awaitable<Response> {
        if ($this->shouldSpecifyTrustedHosts()) {
            $host = $request->host();
            $trusted = Vec\filter_nulls($this->hosts());
            if (
                !C\any(
                    $trusted,
                    $pattern ==> \preg_match('{'.$pattern.'}i', $host) === 1,
                )
            )
                throw
                    new \Hacklar\HttpError(400, 'Untrusted Host "'.$host.'".');
        }
        return await $next($request);
    }

    public static function at(
        ?TrustedHosts $hosts,
        bool $subdomains = true,
    ): void {
        self::$alwaysTrust = $hosts;
        self::$subdomains = $subdomains;
    }

    protected function shouldSpecifyTrustedHosts(): bool {
        return !$this->app->isLocal() && !$this->app->runningUnitTests();
    }

    protected function allSubdomainsOfApplicationUrl(): ?string {
        $host = $this->applicationHost();
        return $host is null ? null : '^(.+\.)?'.\preg_quote($host).'$';
    }

    protected function applicationUrlWithoutSubdomains(): ?string {
        $host = $this->applicationHost();
        return $host is null ? null : '^'.\preg_quote($host).'$';
    }

    private function applicationHost(): ?string {
        $url = $this->appUrl ?? \Illuminate\Support\Env::get('APP_URL', '');
        $host = \parse_url($url, \PHP_URL_HOST);
        return $host is string && $host !== '' ? Str\lowercase($host) : null;
    }

    public static function flushState(): void {
        self::$alwaysTrust = null;
        self::$subdomains = null;
    }
}
