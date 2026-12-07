namespace HackCompat\Http;

use namespace HH\Lib\{C, Str, Vec};
use type Illuminate\Http\{Request, Response};
use type Illuminate\Http\Middleware\CorsOptions;

// A port of fruitcake/php-cors's CorsService, which Laravel's HandleCors
// delegates to. The options are Laravel's `cors` config.
final class CorsService {
    private vec<string> $allowedOrigins;
    private vec<string> $allowedOriginsPatterns;
    private vec<string> $allowedMethods;
    private vec<string> $allowedHeaders;
    private vec<string> $exposedHeaders;
    private ?int $maxAge;
    private bool $supportsCredentials;
    private bool $allowAllOrigins;
    private bool $allowAllMethods;
    private bool $allowAllHeaders;

    public function __construct(CorsOptions $options) {
        $origins = $options['allowed_origins'] ?? vec['*'];
        $this->allowedMethods = Vec\map(
            $options['allowed_methods'] ?? vec['*'],
            $method ==> Str\uppercase($method),
        );
        $this->allowedHeaders = Vec\map(
            $options['allowed_headers'] ?? vec['*'],
            $header ==> Str\lowercase($header),
        );
        $this->exposedHeaders = $options['exposed_headers'] ?? vec[];
        $this->maxAge = Shapes::idx($options, 'max_age', 0);
        $this->supportsCredentials = $options['supports_credentials'] ?? false;
        $this->allowAllOrigins = C\contains($origins, '*');
        $this->allowAllMethods = C\contains($this->allowedMethods, '*');
        $this->allowAllHeaders = C\contains($this->allowedHeaders, '*');
        $patterns = $options['allowed_origins_patterns'] ?? vec[];
        $this->allowedOrigins = vec[];
        if (!$this->allowAllOrigins) {
            foreach ($origins as $origin) {
                if (Str\contains($origin, '*'))
                    $patterns[] = self::convertWildcardToPattern($origin);
                else
                    $this->allowedOrigins[] = $origin;
            }
        }
        $this->allowedOriginsPatterns = $patterns;
    }

    public function isCorsRequest(Request $request): bool {
        return $request->header('Origin') is nonnull;
    }

    public function isPreflightRequest(Request $request): bool {
        return $request->method === 'OPTIONS' &&
            $request->header('Access-Control-Request-Method') is nonnull;
    }

    public function handlePreflightRequest(Request $request): Response {
        return
            $this->addPreflightRequestHeaders(new Response('', 204), $request);
    }

    public function addPreflightRequestHeaders(
        Response $response,
        Request $request,
    ): Response {
        $this->configureAllowedOrigin($response, $request);
        if (C\contains_key($response->headers, 'Access-Control-Allow-Origin')) {
            $this->configureAllowCredentials($response);
            $this->configureAllowedMethods($response, $request);
            $this->configureAllowedHeaders($response, $request);
            $this->configureMaxAge($response);
        }
        return $response;
    }

    public function isOriginAllowed(Request $request): bool {
        if ($this->allowAllOrigins) return true;
        $origin = $request->header('Origin') ?? '';
        if (C\contains($this->allowedOrigins, $origin)) return true;
        foreach ($this->allowedOriginsPatterns as $pattern) {
            /* HAKANA_IGNORE[NonLiteralRegex] Configured origin patterns. */
            if (\preg_match($pattern, $origin) === 1) return true;
        }
        return false;
    }

    public function addActualRequestHeaders(
        Response $response,
        Request $request,
    ): Response {
        $this->configureAllowedOrigin($response, $request);
        if (C\contains_key($response->headers, 'Access-Control-Allow-Origin')) {
            $this->configureAllowCredentials($response);
            $this->configureExposedHeaders($response);
        }
        return $response;
    }

    public function varyHeader(Response $response, string $header): void {
        $vary = $response->headers['Vary'] ?? null;
        if ($vary is null) {
            $response->headers['Vary'] = $header;
        } else if (!C\contains(Str\split($vary, ', '), $header)) {
            $response->headers['Vary'] = $vary.', '.$header;
        }
    }

    private function configureAllowedOrigin(
        Response $response,
        Request $request,
    ): void {
        if ($this->allowAllOrigins && !$this->supportsCredentials) {
            $response->headers['Access-Control-Allow-Origin'] = '*';
        } else if ($this->isSingleOriginAllowed()) {
            $response->headers['Access-Control-Allow-Origin'] =
                $this->allowedOrigins[0];
        } else {
            if (
                $this->isCorsRequest($request) &&
                $this->isOriginAllowed($request)
            )
                $response->headers['Access-Control-Allow-Origin'] =
                    $request->header('Origin') ?? '';
            $this->varyHeader($response, 'Origin');
        }
    }

    private function isSingleOriginAllowed(): bool {
        if (
            $this->allowAllOrigins || !C\is_empty($this->allowedOriginsPatterns)
        )
            return false;
        return C\count($this->allowedOrigins) === 1;
    }

    private function configureAllowedMethods(
        Response $response,
        Request $request,
    ): void {
        if ($this->allowAllMethods) {
            $allowMethods = Str\uppercase(
                $request->header('Access-Control-Request-Method') ?? '',
            );
            $this->varyHeader($response, 'Access-Control-Request-Method');
        } else {
            $allowMethods = Str\join($this->allowedMethods, ', ');
        }
        $response->headers['Access-Control-Allow-Methods'] = $allowMethods;
    }

    private function configureAllowedHeaders(
        Response $response,
        Request $request,
    ): void {
        if ($this->allowAllHeaders) {
            $allowHeaders =
                $request->header('Access-Control-Request-Headers') ?? '';
            $this->varyHeader($response, 'Access-Control-Request-Headers');
        } else {
            $allowHeaders = Str\join($this->allowedHeaders, ', ');
        }
        $response->headers['Access-Control-Allow-Headers'] = $allowHeaders;
    }

    private function configureAllowCredentials(Response $response): void {
        if ($this->supportsCredentials)
            $response->headers['Access-Control-Allow-Credentials'] = 'true';
    }

    private function configureExposedHeaders(Response $response): void {
        if (!C\is_empty($this->exposedHeaders))
            $response->headers['Access-Control-Expose-Headers'] =
                Str\join($this->exposedHeaders, ', ');
    }

    private function configureMaxAge(Response $response): void {
        if ($this->maxAge is nonnull)
            $response->headers['Access-Control-Max-Age'] =
                (string)$this->maxAge;
    }

    // "*.example.com" as an anchored pattern where * matches anything.
    private static function convertWildcardToPattern(string $pattern): string {
        return '#^'.
            Str\replace(\preg_quote($pattern, '#') as string, '\\*', '.*').
            '\\z#u';
    }

}
