namespace Illuminate\Http\Middleware;

use namespace HH\Lib\{C, Regex, Str, Vec};
// Apply before middleware that consumes the client address or public origin.
// Walk the forwarding chain from the socket peer toward the client.
final class TrustProxies {
    private vec<(string, int)> $networks = vec[];
    public function __construct(vec<string> $ranges) {
        foreach ($ranges as $range) {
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
            $this->networks[] = tuple($network, $bits);
        }
    }
    private function trusted(string $address): bool {
        $ip = \inet_pton($address);
        if (!($ip is string)) return false;
        foreach ($this->networks as list($network, $bits)) {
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
        if (!$this->trusted($request->remoteAddress)) return $next($request);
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
                !$this->trusted($client) ||
                \filter_var($hop, \FILTER_VALIDATE_IP) === false
            ) break;
            $client = $hop;
        }
        $request->remoteAddress = $client;
        return $next($request);
    }
}
