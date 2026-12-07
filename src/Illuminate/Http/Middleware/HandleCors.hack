namespace Illuminate\Http\Middleware;

use namespace HH\Lib\{C, Str};
final class HandleCors {
    private keyset<string> $headers = keyset[];
    public function __construct(
        private keyset<string> $origins,
        private keyset<string> $methods,
        keyset<string> $headers,
        private bool $credentials,
    ) {
        foreach ($headers as $name)
            $this->headers[] = Str\lowercase($name);
    }

    public async function handle(
        \Illuminate\Http\Request $request,
        \HackCompat\Handler $next,
    ): Awaitable<\Illuminate\Http\Response> {
        $origin = $request->headers['origin'] ?? '';
        $allowed = $origin !== '' && C\contains($this->origins, $origin);
        $method = $request->headers['access-control-request-method'] ?? '';
        $preflight =
            $request->method === 'OPTIONS' && $origin !== '' && $method !== '';
        if ($preflight) {
            $allowed = $allowed && C\contains($this->methods, $method);
            $asked = $request->headers['access-control-request-headers'] ?? '';
            foreach (Str\split($asked, ',') as $name) {
                $name = Str\lowercase(Str\trim($name));
                if ($name !== '' && !C\contains($this->headers, $name))
                    $allowed = false;
            }
            $response = new \Illuminate\Http\Response($allowed ? 204 : 403, '');
            if ($allowed) {
                $response->headers['Access-Control-Allow-Methods'] =
                    Str\join($this->methods, ', ');
                $response->headers['Access-Control-Allow-Headers'] =
                    Str\join($this->headers, ', ');
            }
        } else {
            $response = await $next($request);
            $allowed = $allowed && C\contains($this->methods, $request->method);
        }
        $vary = $response->headers['Vary'] ?? '';
        $varyOn = $request->method === 'OPTIONS'
            ? 'Origin, Access-Control-Request-Method, Access-Control-Request-Headers'
            : 'Origin';
        $response->headers['Vary'] =
            $vary === '' ? $varyOn : $vary.', '.$varyOn;
        if ($allowed) {
            $response->headers['Access-Control-Allow-Origin'] = $origin;
            if ($this->credentials)
                $response->headers['Access-Control-Allow-Credentials'] = 'true';
        }
        return $response;
    }
}
