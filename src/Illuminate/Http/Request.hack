namespace Illuminate\Http;

use namespace HH\Lib\{C, Dict, IO, Str};
use type \Illuminate\Routing\Route;
final class Request {
    use Concerns\InteractsWithInput;

    public \Illuminate\Support\Defer\DeferredCallbackCollection $deferred;
    public \Illuminate\Log\Context\Repository $context;
    public ?string $principal = null;
    public ?string $csrfToken = null;
    public ?\Illuminate\Session\Store $session = null;
    public ?\Illuminate\Log\Logger $logger = null;
    public ?\Lara\Span $span = null;
    private ?(function(): ?Route) $routeResolver = null;
    private ?nonnull $authenticatedUser = null;
    private int $sessionAuthVersion = 0;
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
        private dict<arraykey, mixed> $uploads = dict[],
        private ?IO\ReadHandle $rawBody = null,
    ) {
        $this->headers = $headers;
        $this->cookies = $cookies;
        $this->deferred =
            new \Illuminate\Support\Defer\DeferredCallbackCollection();
        $this->context = new \Illuminate\Log\Context\Repository();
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
        \Lara\BrowserSessionIdentity $identity,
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

    public function user<<<__Enforceable>> reify TUser as nonnull>(): ?TUser {
        $user = $this->authenticatedUser;
        return $user is TUser ? $user : null;
    }

    public function sessionAuthVersion(): int {
        return $this->sessionAuthVersion;
    }

    public function clearSessionUser(): void {
        $this->sessionAuthVersion++;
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
    public function prefers(vec<string> $offered): ?string {
        $accept = Str\lowercase($this->header('accept') ?? '');
        if (Str\trim($accept) === '') return $offered[0] ?? null;
        $best = null;
        $bestQuality = 0.0;
        $bestPosition = \PHP_INT_MAX;
        foreach ($offered as $type) {
            $candidate = Str\lowercase($type);
            $major = Str\split($candidate, '/', 2)[0];
            $specificity = -1;
            $quality = 0.0;
            $position = 0;
            foreach (Str\split($accept, ',') as $i => $range) {
                $parts = Str\split($range, ';');
                $media = Str\trim($parts[0]);
                $match = $media === $candidate
                    ? 2
                    : (
                        $media === $major.'/*' ? 1 : ($media === '*/*' ? 0 : -1)
                    );
                if ($match < 0 || $match < $specificity) continue;
                $q = 1.0;
                foreach (\HH\Lib\Vec\drop($parts, 1) as $parameter) {
                    $p = Str\split(Str\trim($parameter), '=', 2);
                    if (Str\trim($p[0]) === 'q') {
                        $weight = Str\trim($p[1] ?? '');
                        $q = \HH\Lib\Regex\matches(
                            $weight,
                            re'/^(?:0(?:\.[0-9]{0,3})?|1(?:\.0{0,3})?)$/D',
                        )
                            ? (float)$weight
                            : 0.0;
                    }
                }
                if ($match === $specificity && $q <= $quality) continue;
                $specificity = $match;
                $quality = $q;
                $position = $i;
            }
            if (
                $quality > 0.0 &&
                (
                    $quality > $bestQuality ||
                    ($quality === $bestQuality && $position < $bestPosition)
                )
            ) {
                $best = $type;
                $bestQuality = $quality;
                $bestPosition = $position;
            }
        }
        return $best;
    }

    public function files(
        string $field,
    ): dict<string, \Illuminate\Http\UploadedFile> {
        return \Illuminate\Http\UploadedFile::collect($this->uploads, $field);
    }
    public function file(string $path): ?\Illuminate\Http\UploadedFile {
        $base = Str\split($path, '.', 2)[0];
        return $this->files($base)[$path] ?? null;
    }
    public function isForm(): bool {
        $type = Str\lowercase(
            Str\trim(Str\split($this->header('content-type') ?? '', ';', 2)[0]),
        );
        return $type === 'application/x-www-form-urlencoded' ||
            $type === 'multipart/form-data';
    }
    public function input(): dict<arraykey, mixed> {
        $source = $this->getInputSource();
        foreach ($this->query as $key => $value)
            if (!C\contains_key($source, $key)) $source[$key] = $value;
        return $source;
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
        $current = $this->input();
        return $this->merge(
            Dict\filter_keys(
                $input,
                $key ==> !self::hasInputPath($current, $key),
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

    private static function inputPathKey(
        KeyedContainer<arraykey, mixed> $input,
        string $segment,
    ): arraykey {
        if (C\contains_key($input, $segment)) return $segment;
        $index = (int)$segment;
        return (string)$index === $segment ? $index : $segment;
    }

    private static function hasInputPath(
        dict<arraykey, mixed> $input,
        arraykey $key,
    ): bool {
        if (C\contains_key($input, $key)) return true;
        if ($key is int) return false;
        $value = $input;
        foreach (Str\split($key, '.') as $segment) {
            if (!($value is dict<_, _> || $value is vec<_>)) return false;
            $index = self::inputPathKey($value, $segment);
            if (!C\contains_key($value, $index)) return false;
            $value = \HH\idx($value, $index);
        }
        return true;
    }

    private static function writeInputPath(
        inout dict<arraykey, mixed> $input,
        string $path,
        mixed $value,
    ): void {
        $parts = Str\split($path, '.', 2);
        $key = self::inputPathKey($input, $parts[0]);
        $tail = $parts[1] ?? null;
        if ($tail is null) {
            $input[$key] = $value;
            return;
        }
        $current = $input[$key] ?? null;
        $child = $current is dict<_, _> || $current is vec<_>
            ? dict($current)
            : dict[];
        self::writeInputPath(inout $child, $tail, $value);
        $input[$key] = $current is vec<_> && \HH\is_list_like($child)
            ? vec($child)
            : $child;
    }

    public function isJson(): bool {
        $type = Str\lowercase($this->header('content-type') ?? '');
        return Str\contains($type, '/json') || Str\contains($type, '+json');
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
        $data = \json_decode($this->body, true, 512, \JSON_FB_HACK_ARRAYS);
        if ($data is dict<_, _>) return $data;
        if ($data is vec<_>) return dict($data);
        return $data is nonnull ? dict[0 => $data] : dict[];
    }
}
