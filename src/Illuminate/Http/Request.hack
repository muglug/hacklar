namespace Illuminate\Http;

use namespace HH\Lib\{C, Dict, IO, Regex, Str, Vec};
use type Illuminate\Routing\Route;
use type Illuminate\Support\Traits\DataKeys;
use type Hacklar\PrecognitiveFields;
final class Request {
    use \Illuminate\Support\Traits\Conditionable;

    // Trusted proxy header bits, as Symfony numbers them. TrustProxies
    // honours FOR, HOST, PORT and PROTO; FORWARDED and PREFIX are unused.
    const int HEADER_FORWARDED = 0b000001;
    const int HEADER_X_FORWARDED_FOR = 0b000010;
    const int HEADER_X_FORWARDED_HOST = 0b000100;
    const int HEADER_X_FORWARDED_PROTO = 0b001000;
    const int HEADER_X_FORWARDED_PORT = 0b010000;
    const int HEADER_X_FORWARDED_PREFIX = 0b100000;
    const int HEADER_X_FORWARDED_AWS_ELB = 0b0011010;

    use Concerns\InteractsWithInput;
    use Concerns\InteractsWithContentTypes;

    public \Illuminate\Support\Defer\DeferredCallbackCollection $deferred;
    public \Illuminate\Support\Defer\DeferredCallbackCollection
        $afterResponseCallbacks;
    public \Illuminate\Log\Context\Repository $context;
    public \Hacklar\HttpMiddlewareStack $middlewareStack;
    public ?string $principal = null;
    // Set by the HTTP kernel when it starts handling the request.
    public ?\DateTimeImmutable $startedAt = null;
    public int $startedNs = 0;
    public ?string $csrfToken = null;
    public ?\Illuminate\Session\Store $session = null;
    public ?\Illuminate\Log\Logger $logger = null;
    public ?\Laravel\Tracing\Span $span = null;
    private ?(function(): ?Route) $routeResolver = null;
    private ?nonnull $authenticatedUser = null;
    private ?(function(): ?nonnull) $userResolver = null;
    private ?string $locale = null;
    private string $defaultLocale = 'en';
    private int $sessionAuthVersion = 0;
    private bool $sessionRecalled = false;
    private bool $precognitive = false;
    private bool $handlesPrecognition = false;
    private ?shape(
        'body' => string,
        'input' => dict<arraykey, mixed>,
    ) $normalizedJson = null;
    public function __construct(
        public string $method,
        public string $path,
        public string $body = '',
        dict<string, string> $headers = dict[],
        dict<string, string> $cookies = dict[],
        public dict<arraykey, mixed> $query = dict[],
        public string $remoteAddress = '',
        public dict<arraykey, mixed> $form = dict[],
        public string $rawQuery = '',
        public string $scheme = 'http',
        dict<arraykey, mixed> $uploads = dict[],
        private ?IO\ReadHandle $rawBody = null,
    ) {
        $this->headers = $headers;
        $this->cookies = $cookies;
        $this->uploads = $uploads;
        $this->deferred =
            new \Illuminate\Support\Defer\DeferredCallbackCollection();
        $this->afterResponseCallbacks =
            new \Illuminate\Support\Defer\DeferredCallbackCollection();
        $this->context = new \Illuminate\Log\Context\Repository();
        $this->middlewareStack = new \Hacklar\HttpMiddlewareStack();
    }

    public function route(): ?Route {
        $resolver = $this->routeResolver;
        return $resolver is null ? null : $resolver();
    }

    public function setRouteResolver((function(): ?Route) $callback): this {
        $this->routeResolver = $callback;
        return $this;
    }

    public function setSessionUser(
        \Hacklar\BrowserSessionIdentity $identity,
        nonnull $user,
    ): void {
        $this->setRequestUser($identity['principal'], $user);
        $this->csrfToken = $identity['csrf'];
    }

    public function setRequestUser(string $principal, ?nonnull $user): void {
        $this->principal = $principal;
        $this->authenticatedUser = $user;
        $this->csrfToken = null;
    }

    // The authenticated user, or what the user resolver returns when no
    // guard has set one.
    public function user<<<__Enforceable>> reify TUser as nonnull>(): ?TUser {
        $user = $this->authenticatedUser;
        if ($user is null) {
            $resolver = $this->userResolver;
            $user = $resolver is nonnull ? $resolver() : null;
        }
        return $user is TUser ? $user : null;
    }

    public function setUserResolver((function(): ?nonnull) $callback): this {
        $this->userResolver = $callback;
        return $this;
    }

    public function getUserResolver(): (function(): ?nonnull) {
        $resolver = $this->userResolver;
        if ($resolver is nonnull) return $resolver;
        return () ==> $this->authenticatedUser;
    }

    // The user name from Basic Authorization credentials.
    public function getUser(): ?string {
        return $this->basicCredentials()[0] ?? null;
    }

    // The password from Basic Authorization credentials.
    public function getPassword(): ?string {
        return $this->basicCredentials()[1] ?? null;
    }

    private function basicCredentials(): ?(string, string) {
        $header = Str\trim($this->header('Authorization') ?? '');
        if (!Str\starts_with_ci($header, 'basic ')) return null;
        $decoded = \base64_decode(Str\trim(Str\slice($header, 6)), true);
        if (!($decoded is string)) return null;
        $parts = Str\split($decoded, ':', 2);
        return tuple($parts[0], $parts[1] ?? '');
    }

    public function setRequestLocale(string $locale): void {
        $this->locale = $locale;
    }

    public function setDefaultRequestLocale(string $locale): void {
        $this->defaultLocale = $locale;
    }

    public function getLocale(): string {
        return $this->locale ?? $this->defaultLocale;
    }

    // Laravel registers these as request macros over the URL facade; the
    // URL generator is passed explicitly here.
    public function hasValidSignature(
        \Illuminate\Routing\UrlGenerator $urls,
        bool $absolute = true,
    ): bool {
        return $urls->hasValidSignature($this, $absolute);
    }

    public function hasValidRelativeSignature(
        \Illuminate\Routing\UrlGenerator $urls,
    ): bool {
        return $urls->hasValidSignature($this, false);
    }

    public function hasValidSignatureWhileIgnoring(
        \Illuminate\Routing\UrlGenerator $urls,
        \Illuminate\Routing\SignatureQueryIgnore $ignoreQuery,
        bool $absolute = true,
    ): bool {
        return $urls->hasValidSignature($this, $absolute, $ignoreQuery);
    }

    public function hasValidRelativeSignatureWhileIgnoring(
        \Illuminate\Routing\UrlGenerator $urls,
        \Illuminate\Routing\SignatureQueryIgnore $ignoreQuery,
    ): bool {
        return $urls->hasValidSignature($this, false, $ignoreQuery);
    }

    public function sessionAuthVersion(): int {
        return $this->sessionAuthVersion;
    }

    public function markSessionRecalled(): void {
        $this->clearSessionUser();
        $this->sessionRecalled = true;
    }

    public function sessionWasRecalled(): bool {
        return $this->sessionRecalled;
    }

    public function clearSessionUser(): void {
        $this->sessionAuthVersion++;
        $this->sessionRecalled = false;
        $this->authenticatedUser = null;
        $this->principal = null;
        $this->csrfToken = null;
    }

    public static function capture(
        ?(function(string, string): bool) $streamBody = null,
    ): \Illuminate\Http\Request {
        $server = \HH\global_get('_SERVER') as dict<_, _>;
        $method = ($server['REQUEST_METHOD'] ?? null) as string;
        $uri = ($server['REQUEST_URI'] ?? null) as string;
        $parts = Str\split($uri, '?', 2);
        $stream = $streamBody is nonnull && $streamBody($method, $parts[0]);
        $body = '';
        if (!$stream) $body = \file_get_contents('php://input') as string;
        $headers = dict[];
        foreach (\HH\get_headers_secure() as $key => $values) {
            $name = Str\lowercase($key);
            $headers[$name] =
                Str\join($values, $name === 'cookie' ? '; ' : ', ');
        }
        $cookies = dict[];
        foreach (
            \HH\parse_cookies($headers['cookie'] ?? '') as $key => $value
        ) {
            if ($key is string && $value is string) $cookies[$key] = $value;
        }
        $query = \HH\global_get('_GET') as dict<_, _>;
        return new \Illuminate\Http\Request(
            $method,
            $parts[0],
            $body,
            $headers,
            $cookies,
            $query,
            ($server['REMOTE_ADDR'] ?? '') as string,
            \HH\global_get('_POST') as dict<_, _>,
            $parts[1] ?? '',
            ($server['HTTPS'] ?? '') === 'on' ||
            ($server['HTTPS'] ?? '') === '1'
                ? 'https'
                : 'http',
            \HH\global_get('_FILES') as dict<_, _>,
            $stream ? IO\request_input() : null,
        );
    }

    public function bodyStream(): IO\ReadHandle {
        return $this->rawBody ?? new IO\MemoryHandle($this->body);
    }

    public function url(): string {
        return $this->requestUrl(false);
    }

    public function fullUrl(): string {
        return $this->requestUrl(true);
    }

    private function requestUrl(bool $withQuery): string {
        $origin = $this->schemeAndHttpHost();
        $path = Str\split($this->path, '?', 2)[0];
        // A missing origin must never turn the request target into a network-path reference.
        $path = '/'.Str\trim_right(Str\trim_left($path, "/\\\t\r\n"), '/');
        $query =
            $withQuery && $this->rawQuery !== '' ? '?'.$this->rawQuery : '';
        if ($origin !== '' && $path === '/' && $query === '') return $origin;
        return $origin.$path.$query;
    }

    public function schemeAndHttpHost(): string {
        $scheme = $this->scheme;
        if ($scheme !== 'http' && $scheme !== 'https') return '';
        $host = $this->httpHost();
        return $host === '' ? '' : $scheme.'://'.$host;
    }

    public function httpHost(): string {
        $authority = $this->authority();
        if ($authority is null) return '';
        list($host, $port) = $authority;
        $default = $this->scheme === 'https' ? 443 : 80;
        return $port is null || $port === $default
            ? $host
            : $host.':'.(string)$port;
    }

    public function host(): string {
        $authority = $this->authority();
        return $authority is null ? '' : $authority[0];
    }

    private function authority(): ?(string, ?int) {
        $authority = Regex\first_match(
            $this->header('host') ?? '',
            re'/^(\[[A-Fa-f0-9:.]+\]|[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]*[A-Za-z0-9])?)*\.?)((?::[0-9]{1,5})?)$/D',
        );
        if ($authority is null) return null;
        $host = Str\lowercase($authority[1]);
        if (Str\starts_with($host, '[')) {
            $address = Str\slice($host, 1, Str\length($host) - 2);
            if (
                !(
                    \filter_var(
                        $address,
                        \FILTER_VALIDATE_IP,
                        \FILTER_FLAG_IPV6,
                    ) is string
                )
            ) {
                return null;
            }
        }
        $port = Str\strip_prefix($authority[2], ':');
        if ($port === '') return tuple($host, null);
        $number = (int)$port;
        if ($number < 1 || $number > 65535) return null;
        return tuple($host, $number);
    }

    public function root(): string {
        return $this->schemeAndHttpHost();
    }

    public function method(): string {
        return Str\uppercase($this->method);
    }

    public function path(): string {
        $path = Str\trim(Str\split($this->path, '?', 2)[0], '/');
        return $path === '' ? '/' : $path;
    }

    public function decodedPath(): string {
        return \rawurldecode($this->path());
    }

    public function segment(int $index, ?string $default = null): ?string {
        $segments = $this->segments();
        $position = $index - 1;
        return $position >= 0 && $position < C\count($segments)
            ? $segments[$position]
            : $default;
    }

    public function segments(): vec<string> {
        return Vec\filter(
            Str\split($this->decodedPath(), '/'),
            $segment ==> $segment !== '',
        );
    }

    public function is(string ...$patterns): bool {
        $path = $this->decodedPath();
        return C\any($patterns, $pattern ==> self::matches($pattern, $path));
    }

    public function routeIs(string ...$patterns): bool {
        $name = $this->route()?->getName();
        return $name is nonnull &&
            C\any($patterns, $pattern ==> self::matches($pattern, $name));
    }

    public function fullUrlIs(string ...$patterns): bool {
        $url = $this->fullUrl();
        return C\any($patterns, $pattern ==> self::matches($pattern, $url));
    }

    private static function matches(string $pattern, string $value): bool {
        if ($pattern === $value) return true;
        $regex = Str\replace(\preg_quote($pattern, '#') as string, '\\*', '.*');
        return \preg_match('#^'.$regex.'\\z#su', $value) === 1;
    }

    public function fullUrlWithQuery(dict<arraykey, mixed> $query): string {
        $question = $this->path() === '/' ? '/?' : '?';
        if (C\is_empty($this->query)) {
            return $this->fullUrl().$question.self::buildQuery($query);
        }
        $merged = $this->query;
        foreach ($query as $key => $value)
            $merged[$key] = $value;
        return $this->url().$question.self::buildQuery($merged);
    }

    public function fullUrlWithoutQuery(DataKeys $keys): string {
        $query = $this->query;
        foreach ($keys is vec<_> ? $keys : vec[$keys] as $key) {
            unset($query[$key]);
        }
        if (C\is_empty($query)) return $this->url();
        return $this->url().
            ($this->path() === '/' ? '/?' : '?').
            self::buildQuery($query);
    }

    private static function buildQuery(dict<arraykey, mixed> $query): string {
        return \http_build_query($query, '', '&', \PHP_QUERY_RFC3986);
    }

    public function secure(): bool {
        return $this->scheme === 'https';
    }

    public function ip(): ?string {
        return $this->remoteAddress === '' ? null : $this->remoteAddress;
    }

    public function ips(): vec<string> {
        $ip = $this->ip();
        return $ip is null ? vec[] : vec[$ip];
    }

    public function userAgent(): ?string {
        return $this->header('user-agent');
    }

    public function server(string $key, ?string $default = null): ?string {
        $server = dict[
            'REQUEST_METHOD' => $this->method(),
            'REQUEST_URI' =>
                $this->path.($this->rawQuery === '' ? '' : '?'.$this->rawQuery),
            'QUERY_STRING' => $this->rawQuery,
            'REMOTE_ADDR' => $this->remoteAddress,
            'SERVER_NAME' => $this->host(),
        ];
        if ($this->secure()) $server['HTTPS'] = 'on';
        foreach ($this->headers as $name => $value) {
            $server['HTTP_'.Str\uppercase(Str\replace($name, '-', '_'))] =
                $value;
        }
        return idx($server, $key, $default);
    }

    public function fingerprint(): string {
        $route = $this->route();
        if ($route is null) {
            throw new \RuntimeException(
                'Unable to generate fingerprint. Route unavailable.',
            );
        }
        return \hash('sha1', Str\join(
            Vec\concat(
                Vec\map($route->methods(), $method ==> (string)$method),
                vec[
                    $route->getDomain() ?? '',
                    $route->uri(),
                    $this->ip() ?? '',
                ],
            ),
            '|',
        )) as string;
    }

    public function getRouteResolver(): (function(): ?Route) {
        return $this->routeResolver ?? () ==> null;
    }

    public function hasSession(): bool {
        return $this->session is nonnull;
    }

    public function getSession(): \Illuminate\Session\Store {
        $session = $this->session;
        if ($session is null) {
            throw new \RuntimeException('Session store not set on request.');
        }
        return $session;
    }

    public function session(): \Illuminate\Session\Store {
        return $this->getSession();
    }

    public function setLaravelSession(
        \Illuminate\Session\Store $session,
    ): void {
        $this->session = $session;
    }

    public function instance(): this {
        return $this;
    }

    public function toArray(): dict<arraykey, mixed> {
        return $this->all();
    }

    public function offsetExists(arraykey $offset): bool {
        return $this->has($offset);
    }

    public function offsetGet(arraykey $offset): mixed {
        return $this->data($offset);
    }

    public function offsetSet(arraykey $offset, mixed $value): void {
        $source = $this->getInputSource();
        $source[$offset] = $value;
        $this->replace($source);
    }

    public function offsetUnset(arraykey $offset): void {
        $source = $this->getInputSource();
        unset($source[$offset]);
        $this->replace($source);
    }

    public function get(arraykey $key, mixed $default = null): mixed {
        if (C\contains_key($this->query, $key)) return $this->query[$key];
        return C\contains_key($this->form, $key) ? $this->form[$key] : $default;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Form consumers may supply a fallback. */
    public function post(?arraykey $key = null, mixed $default = null): mixed {
        return $key is null
            ? $this->form
            : \Hacklar\DataPath::get($this->form, $key, $default);
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Callers may scope the input to keys. */
    public function fluent(?DataKeys $key = null): \Illuminate\Support\Fluent {
        return new \Illuminate\Support\Fluent($this->array($key));
    }

    public function setJson(dict<arraykey, mixed> $json): this {
        $this->normalizedJson = shape('body' => $this->body, 'input' => $json);
        return $this;
    }

    public function duplicate(
        ?dict<arraykey, mixed> $query = null,
        ?dict<arraykey, mixed> $form = null,
    ): Request {
        $copy = new Request(
            $this->method,
            $this->path,
            $this->body,
            $this->headers,
            $this->cookies,
            $query ?? $this->query,
            $this->remoteAddress,
            $form ?? $this->form,
            $this->rawQuery,
            $this->scheme,
            $this->uploads,
        );
        $copy->session = $this->session;
        $copy->routeResolver = $this->routeResolver;
        $copy->userResolver = $this->userResolver;
        $copy->locale = $this->locale;
        $copy->defaultLocale = $this->defaultLocale;
        $copy->normalizedJson = $this->normalizedJson;
        return $copy;
    }

    public static function createFrom(Request $from): Request {
        return $from->duplicate();
    }

    public function prefetch(): bool {
        return Str\lowercase($this->header('x-moz') ?? '') === 'prefetch' ||
            Str\lowercase($this->header('purpose') ?? '') === 'prefetch' ||
            Str\lowercase(Str\trim(
                Str\split($this->header('sec-purpose') ?? '', ';', 2)[0],
            )) ===
                'prefetch';
    }

    public function isAttemptingPrecognition(): bool {
        return $this->header('precognition') === 'true';
    }

    public function acceptPrecognition(): void {
        $this->handlesPrecognition = true;
        $this->precognitive = $this->isAttemptingPrecognition();
    }

    public function handlesPrecognition(): bool {
        return $this->handlesPrecognition;
    }

    public function precognitiveFields(): ?PrecognitiveFields {
        $header = $this->header('Precognition-Validate-Only');
        return $header is null ? null : new PrecognitiveFields($header);
    }

    public function filterPrecognitiveRules<TRule>(
        dict<string, TRule> $rules,
    ): dict<string, TRule> {
        $fields = $this->precognitiveFields();
        return $fields is null
            ? $rules
            : Dict\filter_keys($rules, $key ==> $fields->includes($key));
    }

    public function isPrecognitive(): bool {
        return $this->precognitive;
    }

    public function isForm(): bool {
        $type = Str\lowercase(
            Str\trim(Str\split($this->header('content-type') ?? '', ';', 2)[0]),
        );
        return $type === 'application/x-www-form-urlencoded' ||
            $type === 'multipart/form-data';
    }
    // Body input with query values for keys the body doesn't set: Laravel's
    // input() with no key, typed.
    protected function mergedInput(): dict<arraykey, mixed> {
        $source = $this->getInputSource();
        foreach ($this->query as $key => $value)
            if (!C\contains_key($source, $key)) $source[$key] = $value;
        return $source;
    }

    public function old(?string $key = null, mixed $default = null): mixed {
        $session = $this->session;
        return $session is nonnull
            ? $session->getOldInput($key, $default)
            : $default;
    }

    public function flash(): void {
        $this->flashInput($this->mergedInput());
    }

    public function flashOnly(DataKeys $keys, arraykey ...$more): void {
        $this->flashInput(
            self::onlyInputPaths($this->mergedInput(), $keys, $more),
        );
    }

    public function flashExcept(DataKeys $keys, arraykey ...$more): void {
        $input = $this->mergedInput();
        foreach (self::keyList($keys, $more) as $key) {
            // After removing the literal key, also remove its nested or numeric alias.
            unset($input[$key]);
            if ($key is string) {
                self::removeInputPath(inout $input, $key);
            }
        }
        $this->flashInput($input);
    }

    public function flush(): void {
        $this->flashInput(dict[]);
    }

    private function flashInput(dict<arraykey, mixed> $input): void {
        $session = $this->session;
        invariant($session is nonnull, 'Flashing input requires a session');
        $session->flashInput(self::withoutUploadedFiles($input));
    }

    private static function withoutUploadedFiles(
        KeyedContainer<arraykey, mixed> $input,
    ): dict<arraykey, mixed> {
        $filtered = dict[];
        foreach ($input as $key => $value) {
            if ($value is UploadedFile) continue;
            if ($value is dict<_, _> || $value is vec<_>) {
                $children = self::withoutUploadedFiles($value);
                $value = $value is vec<_> && \HH\is_list_like($children)
                    ? vec($children)
                    : $children;
            }
            $filtered[$key] = $value;
        }
        return $filtered;
    }

    public function merge(dict<arraykey, mixed> $input): this {
        $source = $this->getInputSource();
        foreach ($input as $key => $value) {
            if ($key is int) {
                $source[$key] = $value;
            } else {
                self::writeInputPath(inout $source, $key, $value);
            }
        }
        return $this->replace($source);
    }

    public function mergeIfMissing(dict<arraykey, mixed> $input): this {
        if (C\is_empty($input)) return $this;
        $current = $this->all();
        $missing = new \stdClass();
        return $this->merge(
            Dict\filter_keys(
                $input,
                $key ==>
                    self::readInputPath($current, $key, $missing) === $missing,
            ),
        );
    }

    public function replace(dict<arraykey, mixed> $input): this {
        if ($this->isJson()) {
            $this->normalizedJson =
                shape('body' => $this->body, 'input' => $input);
        } else if ($this->usesQueryInput()) {
            $this->query = $input;
        } else {
            $this->form = $input;
        }
        return $this;
    }

    protected function getInputSource(): dict<arraykey, mixed> {
        if ($this->isJson()) return $this->json();
        return $this->usesQueryInput() ? $this->query : $this->form;
    }

    private function usesQueryInput(): bool {
        return C\contains(keyset['GET', 'HEAD'], Str\uppercase($this->method));
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Query consumers may supply a fallback. */
    public function query(string $key, string $default = ''): string {
        $value = $this->query[$key] ?? null;
        return $value is string ? $value : $default;
    }

    public function json(): dict<arraykey, mixed> {
        $normalized = $this->normalizedJson;
        if ($normalized is nonnull) {
            if ($normalized['body'] === $this->body)
                return $normalized['input'];
            $this->normalizedJson = null;
        }
        // Decoded once per body, as Laravel keeps the json() bag.
        $data = \json_decode($this->body, true, 512, \JSON_FB_HACK_ARRAYS);
        $input = $data is dict<_, _>
            ? $data
            : (
                $data is vec<_>
                    ? dict($data)
                    : ($data is nonnull ? dict[0 => $data] : dict[])
            );
        $this->normalizedJson = shape('body' => $this->body, 'input' => $input);
        return $input;
    }
}
