namespace Illuminate\Http\Middleware;

use namespace HH\Lib\{C, Regex, Str, Vec};
// Apply before middleware that consumes the client address or public origin.
// Walk the forwarding chain from the socket peer toward the client.
final class TrustProxies {
    // Set by at(): proxies every instance trusts instead of its own.
    private static ?vec<string> $alwaysTrustProxies = null;
    private static vec<(string, int)> $alwaysTrustNetworks = vec[];
    private vec<(string, int)> $networks;

    // A range of '*' trusts the connecting address, but none of the hops
    // it forwards for, as Laravel trusts only the calling IP.
    public function __construct(private vec<string> $ranges = vec[]) {
        $this->networks = self::parseNetworks($ranges);
    }

    public static function at(vec<string> $proxies): void {
        self::$alwaysTrustNetworks = self::parseNetworks($proxies);
        self::$alwaysTrustProxies = $proxies;
    }

    public static function flushState(): void {
        self::$alwaysTrustProxies = null;
        self::$alwaysTrustNetworks = vec[];
    }

    protected function proxies(): vec<string> {
        return self::$alwaysTrustProxies ?? $this->ranges;
    }

    private static function parseNetworks(
        vec<string> $ranges,
    ): vec<(string, int)> {
        $networks = vec[];
        foreach ($ranges as $range) {
            if (Str\trim($range) === '*') continue;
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

    private function trusted(string $address, string $peer): bool {
        $ip = \inet_pton($address);
        if (!($ip is string)) return false;
        $proxies = $this->proxies();
        if (
            $address === $peer &&
            C\any($proxies, $range ==> Str\trim($range) === '*')
        ) return true;
        $networks = self::$alwaysTrustProxies is null
            ? $this->networks
            : self::$alwaysTrustNetworks;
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
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $peer = $request->remoteAddress;
        if (!$this->trusted($peer, $peer)) return $next($request);
        $proto = $request->headers['x-forwarded-proto'] ?? '';
        if ($proto === 'http' || $proto === 'https') $request->scheme = $proto;
        $host = $request->headers['x-forwarded-host'] ?? '';
        if (
            Regex\matches(
                $host,
                re'/^(?:[A-Za-z0-9.-]+|\[[a-fA-F0-9:]+\])(?::[0-9]+)?$/D',
            )
        )
            $request->headers['host'] = $host;
        $client = $request->remoteAddress;
        foreach (
            Vec\reverse(
                Str\split($request->headers['x-forwarded-for'] ?? '', ','),
            ) as $hop
        ) {
            $hop = Str\trim($hop);
            if (
                !$this->trusted($client, $peer) ||
                \filter_var($hop, \FILTER_VALIDATE_IP) === false
            ) break;
            $client = $hop;
        }
        $request->remoteAddress = $client;
        return $next($request);
    }
}
