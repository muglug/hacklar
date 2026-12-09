namespace Illuminate\Http;

use namespace HH\Lib\{C, Dict, IO, Regex, Str, Vec};
use type Illuminate\Routing\Route;
use type Illuminate\Support\Traits\DataKeys;
use type Hacklar\PrecognitiveFields;
final class Request implements \HackCompat\Support\InteractsWithData {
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
    // Set by TrustProxies: the untrusted forwarded client addresses.
    public vec<string> $clientIps = vec[];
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

    // Symfony's Request::create: a request for the URI with Symfony's
    // default server parameters. Parameters are the query for GET-like
    // methods and the body for POST, PUT, PATCH and DELETE; headers come
    // from the HTTP_* and CONTENT_* server keys. Files may be
    // UploadedFile values or PHP's $_FILES arrays.
    public static function create(
        string $uri,
        string $method = 'GET',
        dict<arraykey, mixed> $parameters = dict[],
        dict<string, string> $cookies = dict[],
        dict<arraykey, mixed> $files = dict[],
        dict<string, mixed> $server = dict[],
        ?string $content = null,
    ): Request {
        $server = Dict\merge(
            dict[
                'SERVER_NAME' => 'localhost',
                'SERVER_PORT' => 80,
                'HTTP_HOST' => 'localhost',
                'HTTP_USER_AGENT' => 'Symfony',
                'HTTP_ACCEPT' =>
                    'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
                'HTTP_ACCEPT_LANGUAGE' => 'en-us,en;q=0.5',
                'HTTP_ACCEPT_CHARSET' => 'ISO-8859-1,utf-8;q=0.7,*;q=0.7',
                'REMOTE_ADDR' => '127.0.0.1',
                'SCRIPT_NAME' => '',
                'SCRIPT_FILENAME' => '',
                'SERVER_PROTOCOL' => 'HTTP/1.1',
                'REQUEST_TIME' => \time(),
                'REQUEST_TIME_FLOAT' => \microtime(true),
            ],
            $server,
        );
        $method = Str\uppercase($method);
        $server['PATH_INFO'] = '';
        $server['REQUEST_METHOD'] = $method;

        $parsed = \parse_url(Regex\matches($uri, re'/[?#]/') ? $uri : $uri.'#');
        if (!($parsed is KeyedContainer<_, _>)) {
            throw new \UnexpectedValueException('Invalid URI.');
        }
        $components = dict($parsed);
        if (Str\contains(Regex\replace($uri, re'/[?#].*$/s', ''), '\\')) {
            throw new \UnexpectedValueException(
                'Invalid URI: A URI cannot contain a backslash.',
            );
        }
        if (Regex\matches($uri, re'/[\r\n\t]/')) {
            throw new \UnexpectedValueException(
                'Invalid URI: A URI cannot contain CR/LF/TAB characters.',
            );
        }
        if (
            $uri !== '' &&
            (\ord($uri[0]) <= 32 || \ord($uri[Str\length($uri) - 1]) <= 32)
        ) {
            throw new \UnexpectedValueException(
                'Invalid URI: A URI must not start nor end with ASCII control characters or spaces.',
            );
        }

        $host = $components['host'] ?? null;
        if ($host is string) {
            $server['SERVER_NAME'] = $host;
            $server['HTTP_HOST'] = $host;
        }
        $scheme = $components['scheme'] ?? null;
        if ($scheme is string) {
            if ($scheme === 'https') {
                $server['HTTPS'] = 'on';
                $server['SERVER_PORT'] = 443;
            } else {
                unset($server['HTTPS']);
                $server['SERVER_PORT'] = 80;
            }
        }
        $port = $components['port'] ?? null;
        if ($port is int) {
            $server['SERVER_PORT'] = $port;
            $server['HTTP_HOST'] =
                (string)($server['HTTP_HOST'] as ?arraykey).':'.(string)$port;
        }
        $user = $components['user'] ?? null;
        if ($user is string) $server['PHP_AUTH_USER'] = $user;
        $pass = $components['pass'] ?? null;
        if ($pass is string) $server['PHP_AUTH_PW'] = $pass;
        $path = $components['path'] ?? null;
        $path = $path is string ? $path : '/';

        $form = dict[];
        $query = dict[];
        if (C\contains(keyset['POST', 'PUT', 'DELETE', 'PATCH'], $method)) {
            if (
                $method !== 'PATCH' && !C\contains_key($server, 'CONTENT_TYPE')
            ) {
                $server['CONTENT_TYPE'] = 'application/x-www-form-urlencoded';
            }
            $form = $parameters;
        } else {
            $query = $parameters;
        }

        $queryString = '';
        $rawQuery = $components['query'] ?? null;
        if ($rawQuery is string) {
            $parsed = null;
            \parse_str(\html_entity_decode($rawQuery), inout $parsed);
            $parsed = dict($parsed as KeyedContainer<_, _>);
            if (!C\is_empty($query)) {
                foreach ($query as $key => $value) {
                    $parsed[$key] = $value;
                }
                $query = $parsed;
                $queryString = \http_build_query($query, '', '&');
            } else {
                $query = $parsed;
                $queryString = $rawQuery;
            }
        } else if (!C\is_empty($query)) {
            $queryString = \http_build_query($query, '', '&');
        }
        $server['REQUEST_URI'] =
            $path.($queryString !== '' ? '?'.$queryString : '');
        $server['QUERY_STRING'] = $queryString;

        $headers = dict[];
        foreach ($server as $key => $value) {
            if ($value is null) continue;
            if (Str\starts_with($key, 'HTTP_')) {
                $name = Str\slice($key, 5);
            } else if (
                C\contains(
                    keyset['CONTENT_TYPE', 'CONTENT_LENGTH', 'CONTENT_MD5'],
                    $key,
                )
            ) {
                $name = $key;
            } else {
                continue;
            }
            $headers[Str\lowercase(Str\replace($name, '_', '-'))] =
                (string)($value as arraykey);
        }
        $authUser = $server['PHP_AUTH_USER'] ?? null;
        if ($authUser is string && !C\contains_key($headers, 'authorization')) {
            $headers['authorization'] = 'Basic '.
                \base64_encode(
                    $authUser.':'.(string)($server['PHP_AUTH_PW'] ?? ''),
                );
        }

        $request = new Request(
            $method,
            $path,
            $content ?? '',
            $headers,
            $cookies,
            $query,
            (string)($server['REMOTE_ADDR'] as ?arraykey),
            $form,
            $queryString,
            ($server['HTTPS'] ?? null) === 'on' ? 'https' : 'http',
        );
        $request->serverParameters = $server;
        foreach ($files as $key => $file) {
            $request->uploads[$key] = null;
            $request->convertedFiles[$key] = self::createFileTree($file);
        }
        return $request;
    }

    // Symfony's FileBag conversion: UploadedFile values stay, PHP's
    // $_FILES arrays become UploadedFile values (none for
    // UPLOAD_ERR_NO_FILE), and empty branches are dropped.
    private static function createFileTree(mixed $file): ?UploadedFileTree {
        if ($file is UploadedFile) return $file;
        if (!($file is dict<_, _> || $file is vec<_>)) return null;
        $fields = Vec\sort(Vec\filter(
            Vec\map(Vec\keys($file), $key ==> (string)$key),
            $key ==> $key !== 'full_path',
        ));
        if ($fields === vec['error', 'name', 'size', 'tmp_name', 'type']) {
            $info = dict($file);
            $names = $info['name'] ?? null;
            if ($names is KeyedContainer<_, _>) {
                $children = dict[];
                foreach ($names as $index => $_name) {
                    $child = dict[];
                    foreach ($fields as $field) {
                        $values = $info[$field] ?? null;
                        $child[$field] = $values is KeyedContainer<_, _>
                            ? idx($values, $index)
                            : null;
                    }
                    $children[$index] = $child;
                }
                return self::createFileTree($children);
            }
            $error = $info['error'] ?? null;
            $error = $error is null ? null : (int)($error as arraykey);
            if ($error === \UPLOAD_ERR_NO_FILE) return null;
            $type = $info['type'] ?? null;
            return new UploadedFile(
                (string)(($info['tmp_name'] ?? null) as ?arraykey),
                (string)($names as ?arraykey),
                $type is string ? $type : null,
                $error,
            );
        }
        $out = dict[];
        foreach ($file as $key => $value) {
            $child = self::createFileTree($value);
            if ($child is nonnull) $out[$key] = $child;
        }
        if (C\is_empty($out)) return null;
        return $file is vec<_> && \HH\is_list_like($out) ? vec($out) : $out;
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

    // The client addresses, nearest first: the untrusted forwarded chain
    // TrustProxies recorded, else the connecting address.
    public function ips(): vec<string> {
        if ($this->clientIps !== vec[]) return $this->clientIps;
        $ip = $this->ip();
        return $ip is null ? vec[] : vec[$ip];
    }

    public function userAgent(): ?string {
        return $this->header('user-agent');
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

    // Symfony's SessionNotFoundException is an UnexpectedValueException.
    public function getSession(): \Illuminate\Session\Store {
        $session = $this->session;
        if ($session is null) {
            throw new \UnexpectedValueException(
                'There is currently no session available.',
            );
        }
        return $session;
    }

    public function session(): \Illuminate\Session\Store {
        $session = $this->session;
        if ($session is null) {
            throw new \RuntimeException('Session store not set on request.');
        }
        return $session;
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

    // Input and files, then route parameters, as Laravel's array access.
    public function offsetExists(arraykey $offset): bool {
        $data = $this->all();
        $route = $this->route();
        if ($route is nonnull && $route->hasParameters()) {
            foreach ($route->parameters() as $key => $value) {
                if (!C\contains_key($data, $key)) $data[$key] = $value;
            }
        }
        $missing = new \stdClass();
        return self::readInputPath($data, $offset, $missing) !== $missing;
    }

    public function offsetGet(arraykey $offset): mixed {
        $missing = new \stdClass();
        $value = self::readInputPath($this->all(), $offset, $missing);
        if ($value !== $missing) return $value;
        $route = $this->route();
        return $route is nonnull && $route->hasParameters()
            ? $route->parameter((string)$offset)
            : null;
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

    // Symfony's get(): the query, then the request bag. A JSON request's
    // bag is its decoded body, as Laravel's createFromBase() makes it.
    public function get(arraykey $key, mixed $default = null): mixed {
        if (C\contains_key($this->query, $key)) return $this->query[$key];
        $bag = $this->requestBag();
        return C\contains_key($bag, $key) ? $bag[$key] : $default;
    }

    // Symfony's request bag: the decoded body of a JSON request, else the
    // form parameters.
    protected function requestBag(): dict<arraykey, mixed> {
        return $this->isJson() ? $this->json() : $this->form;
    }

    public function setJson(dict<arraykey, mixed> $json): this {
        $this->normalizedJson = shape('body' => $this->body, 'input' => $json);
        return $this;
    }

    public function duplicate(
        ?dict<arraykey, mixed> $query = null,
        ?dict<arraykey, mixed> $request = null,
    ): Request {
        $copy = new Request(
            $this->method,
            $this->path,
            $this->body,
            $this->headers,
            $this->cookies,
            $query ?? $this->query,
            $this->remoteAddress,
            $request ?? $this->form,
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
        $copy->serverParameters = $this->serverParameters;
        $copy->convertedFiles = $this->convertedFiles;
        return $copy;
    }

    // Laravel's createFrom(): a copy with the session, locale and
    // resolvers. Requests here are final, so there is no $to to fill;
    // FormRequest wraps the copy instead (see FormRequest).
    public static function createFrom(Request $from): Request {
        return $from->duplicate();
    }

    // Laravel's createFromBase() converts a Symfony request. There is no
    // Symfony request here, so the base is another Request: the copy keeps
    // its transport state (method, URI, headers, cookies, input, files,
    // server parameters and body) but not its session, locale or
    // resolvers, and empty file branches are filtered out.
    public static function createFromBase(Request $request): Request {
        $copy = new Request(
            $request->method,
            $request->path,
            $request->body,
            $request->headers,
            $request->cookies,
            $request->query,
            $request->remoteAddress,
            $request->form,
            $request->rawQuery,
            $request->scheme,
            $request->uploads,
        );
        $copy->serverParameters = $request->serverParameters;
        $filtered = $copy->filterFiles($request->convertedFiles);
        foreach ($request->convertedFiles as $key => $file) {
            $copy->convertedFiles[$key] = $filtered is KeyedContainer<_, _> &&
                C\contains_key($filtered, $key)
                ? $file
                : null;
        }
        return $copy;
    }

    // Laravel's filterFiles(): the files without empty values, or null
    // when there are none.
    protected function filterFiles(mixed $files): mixed {
        if (
            $files is null ||
            (($files is dict<_, _> || $files is vec<_>) && C\is_empty($files))
        ) return null;
        if (!($files is dict<_, _> || $files is vec<_>)) return $files;
        $out = dict[];
        foreach ($files as $key => $file) {
            if ($file is dict<_, _> || $file is vec<_>)
                $file = $this->filterFiles($file);
            if (
                $file is null ||
                $file === '' ||
                (($file is dict<_, _> || $file is vec<_>) && C\is_empty($file))
            ) continue;
            $out[$key] = $file;
        }
        return $out;
    }

    // Laravel's uri(): the full URL as a Uri.
    public function uri(): \Illuminate\Support\Uri {
        return \Illuminate\Support\Uri::of($this->fullUrl());
    }

    // Laravel registers validate() and validateWithBag() as request macros
    // in FoundationServiceProvider; here they are methods. Rules are the
    // typed rule sets the Validator takes, and a precognitive request
    // validates only the fields it names.
    public function validate(
        dict<string, \Illuminate\Validation\RuleSet> $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ): dict<arraykey, mixed> {
        $validator = new \Illuminate\Validation\Validator(
            null,
            $this->all(),
            $rules,
            $messages,
            $attributes,
        );
        if ($this->isPrecognitive()) {
            $validator->after(
                \Illuminate\Foundation\Precognition::afterValidationHook($this),
            )
                ->setPrecognitiveFields($this->precognitiveFields());
        }
        return $validator->validate();
    }

    public function validateWithBag(
        string $errorBag,
        dict<string, \Illuminate\Validation\RuleSet> $rules,
        dict<string, string> $messages = dict[],
        dict<string, string> $attributes = dict[],
    ): dict<arraykey, mixed> {
        try {
            return $this->validate($rules, $messages, $attributes);
        } catch (\Illuminate\Validation\ValidationException $e) {
            $e->errorBag = $errorBag;
            throw $e;
        }
    }

    // Symfony accessors Laravel's request inherits.

    public function getMethod(): string {
        return $this->method();
    }

    public function isMethod(string $method): bool {
        return $this->method() === Str\uppercase($method);
    }

    // Symfony's isMethodSafe(): GET, HEAD, OPTIONS and TRACE.
    public function isMethodSafe(): bool {
        return C\contains(
            keyset['GET', 'HEAD', 'OPTIONS', 'TRACE'],
            $this->method(),
        );
    }

    public function getScheme(): string {
        return $this->scheme;
    }

    public function isSecure(): bool {
        return $this->secure();
    }

    public function getHost(): string {
        return $this->host();
    }

    // The port from the Host header, else the scheme's default.
    public function getPort(): int {
        return $this->authority()[1] ?? ($this->scheme === 'https' ? 443 : 80);
    }

    public function getHttpHost(): string {
        return $this->httpHost();
    }

    public function getSchemeAndHttpHost(): string {
        return $this->schemeAndHttpHost();
    }

    public function getUri(): string {
        return $this->fullUrl();
    }

    // The path and query string as the client sent them.
    public function getRequestUri(): string {
        return Str\split($this->path, '?', 2)[0].
            ($this->rawQuery === '' ? '' : '?'.$this->rawQuery);
    }

    public function getPathInfo(): string {
        $path = Str\split($this->path, '?', 2)[0];
        return $path === '' ? '/' : $path;
    }

    public function getQueryString(): ?string {
        return $this->rawQuery === '' ? null : $this->rawQuery;
    }

    public function getClientIp(): ?string {
        return $this->ip();
    }

    public function getClientIps(): vec<string> {
        return $this->ips();
    }

    public function getContent(): string {
        return $this->body;
    }

    public function isXmlHttpRequest(): bool {
        return $this->ajax();
    }

    public function getDefaultLocale(): string {
        return $this->defaultLocale;
    }

    // Symfony's setLocale() and setDefaultLocale(), which Laravel's
    // setRequestLocale() and setDefaultRequestLocale() call.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setLocale(string $locale): void {
        $this->setRequestLocale($locale);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setDefaultLocale(string $locale): void {
        $this->setDefaultRequestLocale($locale);
    }

    // Symfony's setMethod(). Laravel reads the method override from the
    // _method input in getMethod(); this request takes the method it was
    // built with, so the real method and the method are the same.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setMethod(string $method): void {
        $this->method = $method;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRealMethod(): string {
        return $this->method();
    }

    // Symfony's isMethodIdempotent(): methods that may be repeated.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isMethodIdempotent(): bool {
        return C\contains(
            keyset['HEAD', 'GET', 'PUT', 'DELETE', 'TRACE', 'OPTIONS', 'PURGE'],
            $this->method(),
        );
    }

    // Symfony's isMethodCacheable(): GET and HEAD.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isMethodCacheable(): bool {
        return C\contains(keyset['GET', 'HEAD'], $this->method());
    }

    // Symfony's getUserInfo(): the Basic credentials' user, and ":" and
    // the password when there is one.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getUserInfo(): ?string {
        $user = $this->getUser();
        $password = $this->getPassword();
        if ($password is null || $password === '') return $user;
        return ($user ?? '').':'.$password;
    }

    // Symfony's getBaseUrl(), getBasePath() and getScriptName(): the
    // application is served from the root, with no front controller in
    // its URLs, so each is empty.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getBaseUrl(): string {
        return '';
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getBasePath(): string {
        return '';
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getScriptName(): string {
        return '';
    }

    // Symfony's getUriForPath(): the absolute URL of a path.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getUriForPath(string $path): string {
        return $this->getSchemeAndHttpHost().$this->getBaseUrl().$path;
    }

    // Symfony's normalizeQueryString(): the query's pairs sorted by name
    // and encoded per RFC 3986.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function normalizeQueryString(?string $qs): string {
        if ($qs is null || $qs === '') return '';
        $parsed = null;
        \parse_str($qs, inout $parsed);
        if (!($parsed is KeyedContainer<_, _>)) return '';
        $sorted = Dict\sort_by_key(dict($parsed));
        return \http_build_query($sorted, '', '&', \PHP_QUERY_RFC3986);
    }

    // Symfony's getETags(): the If-None-Match entity tags.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getETags(): vec<string> {
        return Vec\filter(
            Regex\split($this->header('if-none-match') ?? '', re'/\s*,\s*/'),
            $tag ==> $tag !== '',
        );
    }

    // Symfony's isNoCache(): a no-cache Cache-Control directive or Pragma.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function isNoCache(): bool {
        return $this->hasDirective('cache-control', 'no-cache') ||
            $this->header('pragma') === 'no-cache';
    }

    // Symfony's preferSafeContent(): a secure request asking for safe
    // content with Prefer: safe (RFC 8674).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function preferSafeContent(): bool {
        return $this->isSecure() && $this->hasDirective('prefer', 'safe');
    }

    private function hasDirective(string $header, string $directive): bool {
        foreach (Str\split($this->header($header) ?? '', ',') as $part) {
            $name = Str\split($part, '=', 2)[0];
            if (Str\lowercase(Str\trim($name)) === $directive) return true;
        }
        return false;
    }

    // Symfony's getCharsets() and getEncodings(): the Accept-Charset and
    // Accept-Encoding values, by quality.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getCharsets(): vec<string> {
        return $this->acceptValues('accept-charset');
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getEncodings(): vec<string> {
        return $this->acceptValues('accept-encoding');
    }

    private function acceptValues(string $header): vec<string> {
        $ranked = vec[];
        foreach (
            Str\split($this->header($header) ?? '', ',') as $index => $item
        ) {
            $parts = Vec\map(Str\split($item, ';'), $part ==> Str\trim($part));
            if ($parts[0] === '') continue;
            $quality = 1.0;
            foreach (Vec\drop($parts, 1) as $parameter) {
                $pair = Str\split($parameter, '=', 2);
                if (Str\trim($pair[0]) === 'q')
                    $quality = (float)Str\trim($pair[1] ?? '1');
            }
            $ranked[] = tuple($parts[0], $quality, $index);
        }
        $ranked = Vec\sort(
            $ranked,
            ($a, $b) ==> $a[1] === $b[1] ? $a[2] <=> $b[2] : $b[1] <=> $a[1],
        );
        return Vec\map($ranked, $entry ==> $entry[0]);
    }

    // Symfony's format registry: the formats set with setFormat(), which
    // take precedence over the built-in ones.
    private static dict<string, vec<string>> $formats = dict[];

    // Symfony's getMimeTypes(): the MIME types of a format.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function getMimeTypes(string $format): vec<string> {
        $custom = self::$formats[$format] ?? null;
        if ($custom is nonnull) return $custom;
        $mime = self::getMimeType($format);
        return $mime is null ? vec[] : vec[$mime];
    }

    // Symfony's getFormat(): the format of a MIME type.
    public function getFormat(?string $mimeType): ?string {
        if ($mimeType is null) return null;
        $canonical = Str\trim(Str\split($mimeType, ';', 2)[0]);
        foreach (self::$formats as $format => $mimeTypes)
            if (
                C\contains($mimeTypes, $mimeType) ||
                C\contains($mimeTypes, $canonical)
            )
                return $format;
        return self::formatOf($mimeType);
    }

    // Symfony's setFormat(): associate a format with MIME types.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setFormat(string $format, vec<string> $mimeTypes): void {
        self::$formats[$format] = $mimeTypes;
    }

    private ?string $requestFormat = null;

    // Symfony's getRequestFormat(): the format set with setRequestFormat()
    // (Symfony also reads a _format route attribute), else the default.
    public function getRequestFormat(?string $default = 'html'): ?string {
        return $this->requestFormat ?? $default;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setRequestFormat(?string $format): void {
        $this->requestFormat = $format;
    }

    // Symfony's getPreferredFormat(): the request format, else the format
    // of the first acceptable content type that has one, else the default.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPreferredFormat(?string $default = 'html'): ?string {
        $format = $this->getRequestFormat(null);
        if ($format is nonnull) return $format;
        foreach ($this->getAcceptableContentTypes() as $mimeType) {
            $format = $this->getFormat($mimeType);
            if ($format is nonnull) return $format;
        }
        return $default;
    }

    // Symfony's setSession(): Laravel's setLaravelSession().
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setSession(\Illuminate\Session\Store $session): void {
        $this->setLaravelSession($session);
    }

    // Symfony's hasPreviousSession(): a session whose cookie the request
    // sent.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function hasPreviousSession(): bool {
        return $this->hasSession() &&
            $this->hasCookie($this->session()->getName());
    }

    // Symfony's getContentTypeFormat(): the format of the Content-Type.
    public function getContentTypeFormat(): ?string {
        $type = $this->header('content-type');
        if ($type is null) return null;
        $mime = Str\lowercase(Str\trim(Str\split($type, ';', 2)[0]));
        foreach (
            vec[
                'html',
                'txt',
                'js',
                'css',
                'json',
                'jsonld',
                'xml',
                'rdf',
                'atom',
                'rss',
                'form',
            ] as $format
        ) {
            if (self::getMimeType($format) === $mime) return $format;
        }
        if (
            $mime === 'application/x-www-form-urlencoded' ||
            $mime === 'multipart/form-data'
        ) return 'form';
        if ($mime === 'application/json' || $mime === 'application/x-json')
            return 'json';
        return null;
    }

    // Symfony's getLanguages(): the Accept-Language tags by quality, with
    // a region written in uppercase after an underscore (en_US).
    public function getLanguages(): vec<string> {
        $header = $this->header('accept-language');
        if ($header is null || Str\trim($header) === '') return vec[];
        $ranked = vec[];
        foreach (Str\split($header, ',') as $index => $item) {
            $parts = Vec\map(Str\split($item, ';'), $part ==> Str\trim($part));
            $tag = $parts[0];
            if ($tag === '') continue;
            $quality = 1.0;
            foreach (Vec\drop($parts, 1) as $parameter) {
                $pair = Str\split($parameter, '=', 2);
                if (Str\trim($pair[0]) === 'q')
                    $quality = (float)Str\trim($pair[1] ?? '1');
            }
            $ranked[] = tuple($tag, $quality, $index);
        }
        $ranked = Vec\sort(
            $ranked,
            ($a, $b) ==> $a[1] === $b[1] ? $a[2] <=> $b[2] : $b[1] <=> $a[1],
        );
        $languages = vec[];
        foreach ($ranked as list($tag, $_quality, $_index)) {
            $codes = Str\split($tag, '-');
            if (C\count($codes) > 1) {
                $first = Str\lowercase($codes[0]);
                $language = $first === 'i' ? Str\lowercase($codes[1]) : $first;
                foreach (Vec\drop($codes, $first === 'i' ? 2 : 1) as $code) {
                    $language .= '_'.Str\uppercase($code);
                }
                $languages[] = $language;
            } else {
                $languages[] = $tag;
            }
        }
        return $languages;
    }

    // Symfony's getPreferredLanguage(): the first accepted language that is
    // offered (matching by primary language as a fallback), or the first
    // offered language; with nothing offered, the first accepted one.
    public function getPreferredLanguage(
        ?vec<string> $locales = null,
    ): ?string {
        $preferred = $this->getLanguages();
        if ($locales is null || C\is_empty($locales))
            return $preferred[0] ?? null;
        if (C\is_empty($preferred)) return $locales[0];
        $normalize = (string $locale) ==>
            Str\lowercase(Str\replace($locale, '-', '_'));
        $offered = Vec\map($locales, $normalize);
        foreach ($preferred as $language) {
            $wanted = $normalize($language);
            foreach ($offered as $index => $locale) {
                if ($locale === $wanted) return $locales[$index];
            }
            $primary = Str\split($wanted, '_', 2)[0];
            foreach ($offered as $index => $locale) {
                if (Str\split($locale, '_', 2)[0] === $primary)
                    return $locales[$index];
            }
        }
        return $locales[0];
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
        $header = $this->header('Precognition-Validate-Only');
        if ($header is null) return $rules;
        $validateOnly = $header === '' ? vec[] : Str\split($header, ',');
        return Dict\filter_keys(
            $rules,
            $key ==>
                $this->shouldValidatePrecognitiveAttribute($key, $validateOnly),
        );
    }

    public function isPrecognitive(): bool {
        return $this->precognitive;
    }

    // Laravel's CanBePrecognitive check: whether the attribute matches one
    // of the patterns, where * stands for one dot segment.
    protected function shouldValidatePrecognitiveAttribute(
        string $attribute,
        vec<string> $validateOnly,
    ): bool {
        foreach ($validateOnly as $pattern) {
            $regex = '/^'.
                Str\replace(
                    \preg_quote($pattern, '/') as string,
                    '\\*',
                    '[^.]+',
                ).
                '$/';
            if (\preg_match($regex, $attribute) === 1) return true;
        }
        return false;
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
