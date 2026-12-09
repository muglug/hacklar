namespace Illuminate\Http\Middleware;

use namespace HH\Lib\{C, Regex, Str, Vec};
use type Illuminate\Http\Request;
// Apply before middleware that consumes the client address or public origin.
// Walk the forwarding chain from the socket peer toward the client.
final class TrustProxies {
    const int DEFAULT_HEADERS = Request::HEADER_X_FORWARDED_FOR |
        Request::HEADER_X_FORWARDED_HOST |
        Request::HEADER_X_FORWARDED_PORT |
        Request::HEADER_X_FORWARDED_PROTO |
        Request::HEADER_X_FORWARDED_PREFIX |
        Request::HEADER_X_FORWARDED_AWS_ELB;

    // Set by at(): proxies every instance trusts instead of its own.
    private static ?vec<string> $alwaysTrustProxies = null;
    private static ?int $alwaysTrustHeaders = null;

    // A range of '*' trusts the connecting address, but none of the hops
    // it forwards for, as Laravel trusts only the calling IP. REMOTE_ADDR
    // names the connecting address too. headers is a bit field of
    // Request::HEADER_* constants.
    public function __construct(
        private vec<string> $ranges = vec[],
        private int $headers = self::DEFAULT_HEADERS,
    ) {
        self::parseNetworks($ranges);
    }

    public static function at(vec<string> $proxies): void {
        self::parseNetworks($proxies);
        self::$alwaysTrustProxies = $proxies;
    }

    public static function withHeaders(int $headers): void {
        self::$alwaysTrustHeaders = $headers;
    }

    public static function flushState(): void {
        self::$alwaysTrustProxies = null;
        self::$alwaysTrustHeaders = null;
    }

    protected function proxies(): vec<string> {
        return self::$alwaysTrustProxies ?? $this->ranges;
    }

    protected function headers(): int {
        $always = self::$alwaysTrustHeaders;
        return $always is nonnull && $always !== 0 ? $always : $this->headers;
    }

    // Laravel also maps HEADER_* names given as strings; Hack callers pass
    // the constants, so only the zero fallback remains.
    protected function getTrustedHeaderNames(): int {
        $headers = $this->headers();
        return $headers === 0 ? self::DEFAULT_HEADERS : $headers;
    }

    private static function parseNetworks(
        vec<string> $ranges,
    ): vec<(string, int)> {
        $networks = vec[];
        foreach ($ranges as $range) {
            $trimmed = Str\trim($range);
            if (
                $trimmed === '*' ||
                $trimmed === '**' ||
                $trimmed === 'REMOTE_ADDR'
            )
                continue;
            $parts = Str\split(Str\trim($range), '/', 2);
            $network = \inet_pton($parts[0]);
            invariant($network is string, 'Invalid trusted proxy address');
            $width = Str\length($network) * 8;
            $text = $parts[1] ?? (string)$width;
            $bits = (int)$text;
            invariant(
                (string)$bits === $text && $bits >= 0 && $bits <= $width,
                'Invalid trusted proxy prefix',
            );
            $networks[] = tuple($network, $bits);
        }
        return $networks;
    }

    private static function trusted(
        vec<(string, int)> $networks,
        string $address,
    ): bool {
        $ip = \inet_pton($address);
        if (!($ip is string)) return false;
        foreach ($networks as list($network, $bits)) {
            if (Str\length($ip) !== Str\length($network)) continue;
            $bytes = $bits >> 3;
            if (Str\slice($ip, 0, $bytes) !== Str\slice($network, 0, $bytes))
                continue;
            $remaining = $bits % 8;
            if (
                $remaining === 0 ||
                (
                    (\ord($network[$bytes]) ^ \ord($ip[$bytes])) >>
                    (8 - $remaining)
                ) ===
                    0
            ) return true;
        }
        return false;
    }

    public function handle(
        Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $this->setTrustedProxyIpAddresses($request);
        return $next($request);
    }

    // Applies the forwarded headers when the connecting address is trusted.
    protected function setTrustedProxyIpAddresses(Request $request): void {
        $proxies = $this->proxies();
        if (
            C\any(
                $proxies,
                $range ==>
                    Str\trim($range) === '*' || Str\trim($range) === '**',
            )
        ) {
            $this->setTrustedProxyIpAddressesToTheCallingIp($request);
            return;
        }
        $this->setTrustedProxyIpAddressesToSpecificIps($request, $proxies);
    }

    protected function setTrustedProxyIpAddressesToSpecificIps(
        Request $request,
        vec<string> $trustedIps,
    ): void {
        $this->applyForwardedHeaders(
            $request,
            self::parseNetworks(Vec\map(
                $trustedIps,
                $ip ==> Str\trim($ip) === 'REMOTE_ADDR'
                    ? $request->remoteAddress
                    : $ip,
            )),
        );
    }

    protected function setTrustedProxyIpAddressesToTheCallingIp(
        Request $request,
    ): void {
        $this->applyForwardedHeaders(
            $request,
            self::parseNetworks(vec[$request->remoteAddress]),
        );
    }

    private function applyForwardedHeaders(
        Request $request,
        vec<(string, int)> $networks,
    ): void {
        $peer = $request->remoteAddress;
        if (!self::trusted($networks, $peer)) return;
        $trust = $this->getTrustedHeaderNames();
        $proto = $request->headers['x-forwarded-proto'] ?? '';
        if (
            ($trust & Request::HEADER_X_FORWARDED_PROTO) !== 0 &&
            ($proto === 'http' || $proto === 'https')
        ) $request->scheme = $proto;
        $host = $request->headers['x-forwarded-host'] ?? '';
        if (
            ($trust & Request::HEADER_X_FORWARDED_HOST) !== 0 &&
            Regex\matches(
                $host,
                re'/^(?:[A-Za-z0-9.-]+|\[[a-fA-F0-9:]+\])(?::[0-9]+)?$/D',
            )
        )
            $request->headers['host'] = $host;
        $port = $request->headers['x-forwarded-port'] ?? '';
        if (
            ($trust & Request::HEADER_X_FORWARDED_PORT) !== 0 &&
            Regex\matches($port, re'/^[0-9]{1,5}$/D') &&
            (int)$port <= 65535
        ) {
            $name = Regex\replace(
                $request->headers['host'] ?? '',
                re'/:[0-9]+$/D',
                '',
            );
            $default = $request->scheme === 'https' ? 443 : 80;
            if ($name !== '')
                $request->headers['host'] =
                    (int)$port === $default ? $name : $name.':'.(int)$port;
        }
        if (($trust & Request::HEADER_X_FORWARDED_FOR) === 0) return;
        $hops = Vec\reverse(
            Str\split($request->headers['x-forwarded-for'] ?? '', ','),
        )
            |> Vec\map($$, $hop ==> Str\trim($hop));
        $client = $peer;
        foreach ($hops as $hop) {
            if (
                !self::trusted($networks, $client) ||
                \filter_var($hop, \FILTER_VALIDATE_IP) === false
            ) break;
            $client = $hop;
        }
        $request->remoteAddress = $client;
        // Laravel's ips(): the forwarded chain nearest first, without the
        // trusted proxies, or the leftmost address when all are trusted.
        $chain = Vec\filter(
            $hops,
            $hop ==> \filter_var($hop, \FILTER_VALIDATE_IP) !== false,
        );
        $untrusted =
            Vec\filter($chain, $hop ==> !self::trusted($networks, $hop));
        $request->clientIps = $untrusted === vec[] ? vec[$client] : $untrusted;
    }
}
