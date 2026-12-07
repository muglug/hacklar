namespace Illuminate\Session;

use namespace HH\Lib\{C, Dict, Regex, SecureRandom, Str, Vec};
use type Illuminate\Contracts\Encryption\Encrypter;
use type HackCompat\Http\Cookie;
use type Illuminate\Http\{Request, Response};
use type Hacklar\{
    RequestAwareSessionStore,
    SessionCookieOptions,
    SessionEntry,
    SessionSerialization,
    SessionStore,
    SessionValues,
};

case type SessionKeys = string | vec<string>;
case type SessionEntries = string | \Hacklar\SessionValues;
case type SessionInput = vec<mixed> | dict<arraykey, mixed>;

/* HAKANA_IGNORE[MissingFinalOrAbstract] The encrypted store specializes serialization hooks. */
class Store {
    const string COOKIE = '__Host-lara-data';
    private keyset<string> $destroyed = keyset[];
    private SessionValues $attributes = dict[];
    private bool $started = false;
    private string $name = self::COOKIE;
    private string $sessionId = '';

    public function __construct(
        string $name,
        private SessionStore $handler,
        ?string $id = null,
        private SessionSerialization $serialization = SessionSerialization::PHP,
        private int $ttl = 7200,
    ) {
        invariant($ttl > 0, 'Session TTL must be positive');
        $this->setName($name);
        $this->setId($id);
    }

    public static async function open(
        SessionStore $store,
        int $ttl,
        Request $request,
        string $name = self::COOKIE,
        SessionSerialization $serialization = SessionSerialization::PHP,
        ?Encrypter $encrypter = null,
    ): Awaitable<Store> {
        $id = $request->cookies[$name] ?? null;
        $session = $encrypter is null
            ? new Store($name, $store, $id, $serialization, $ttl)
            : new EncryptedStore(
                $name,
                $store,
                $encrypter,
                $id,
                $serialization,
                $ttl,
            );
        $session->setRequestOnHandler($request);
        if ($session->isValidId($id)) await $session->start(true);
        else $session->finishStarting();
        return $session;
    }

    public async function start(
        bool $requireExistingId = false,
    ): Awaitable<bool> {
        await $this->loadSession($requireExistingId);
        $this->finishStarting();
        return true;
    }

    private function finishStarting(): void {
        if ($this->token() is null) $this->regenerateToken();
        $this->started = true;
    }

    public function isStarted(): bool {
        return $this->started;
    }

    protected async function loadSession(
        bool $requireExistingId,
    ): Awaitable<void> {
        $stored = await $this->readFromHandler();
        if ($stored is null) {
            if ($requireExistingId) $this->setId(null);
            return;
        }
        $previous = $this->attributes;
        $this->attributes = $stored;
        $this->restoreLegacyFlash($stored);
        $this->attributes = Dict\merge($previous, $this->attributes);
    }

    protected async function readFromHandler(): Awaitable<?SessionValues> {
        $entry = await $this->handler->read(self::storageId($this->sessionId));
        if ($entry is null) return null;
        $contents = $this->prepareForUnserialize($entry['contents']);
        return self::values(self::decode($contents));
    }

    protected function prepareForUnserialize(string $data): string {
        return $data;
    }

    protected function prepareForStorage(string $data): string {
        return $data;
    }

    private static function storageId(string $token): string {
        return \hash('sha256', $token) as string;
    }

    private static function values(mixed $source): \Hacklar\SessionValues {
        $result = dict[];
        if ($source is dict<_, _> || $source is vec<_>) {
            foreach ($source as $key => $value)
                $result[(string)$key] = $value;
        }
        return $result;
    }
    private static function decode(string $contents): mixed {
        return
            Str\starts_with($contents, '{') || Str\starts_with($contents, '[')
                ? \json_decode($contents, true, 512, \JSON_FB_HACK_ARRAYS)
                : \unserialize($contents);
    }

    private function pack(): SessionEntry {
        return shape(
            'revision' => \bin2hex(SecureRandom\string(16)) as string,
            'contents' => $this->prepareForStorage($this->encodeAttributes()),
        );
    }

    private function encodeAttributes(): string {
        if ($this->serialization === SessionSerialization::PHP)
            return \serialize($this->attributes);
        $error = null;
        $contents = \json_encode_with_error($this->attributes, inout $error);
        if ($error is nonnull || !($contents is string))
            throw new \UnexpectedValueException(
                'Unable to encode session attributes',
            );
        return $contents;
    }

    private function restoreLegacyFlash(\Hacklar\SessionValues $stored): void {
        // Earlier sessions stored an envelope containing exactly data and flash.
        $data = $stored['data'] ?? null;
        $flash = $stored['flash'] ?? null;
        if (
            C\count($stored) !== 2 ||
            !($data is dict<_, _> || $data is vec<_>) ||
            !($flash is dict<_, _> || $flash is vec<_>)
        ) return;
        $this->attributes = self::values($data);
        $old = vec[];
        foreach (self::values($flash) as $key => $value) {
            $this->put($key, $value);
            $old[] = $key;
        }
        $this->put('_flash.old', $old);
    }

    public function all(): \Hacklar\SessionValues {
        return $this->attributes;
    }

    public function only(vec<string> $keys): \Hacklar\SessionValues {
        $selected = keyset($keys);
        return Dict\filter_keys(
            $this->attributes,
            $key ==> C\contains($selected, $key),
        );
    }

    public function except(vec<string> $keys): \Hacklar\SessionValues {
        return self::withoutKeys($this->attributes, $keys);
    }

    private static function keys(
        SessionKeys $key,
        vec<string> $more,
    ): vec<string> {
        return $key is string ? Vec\concat(vec[$key], $more) : $key;
    }

    public function exists(SessionKeys $key, string ...$more): bool {
        $missing = new \stdClass();
        return C\every(
            self::keys($key, $more),
            $item ==> $this->get($item, $missing) !== $missing,
        );
    }

    public function missing(SessionKeys $key): bool {
        return !$this->exists($key);
    }

    public function has(SessionKeys $key, string ...$more): bool {
        return C\every(
            self::keys($key, $more),
            $item ==> $this->get($item) is nonnull,
        );
    }

    public function hasAny(SessionKeys $key, string ...$more): bool {
        return C\any(
            self::keys($key, $more),
            $item ==> $this->get($item) is nonnull,
        );
    }

    public function get(string $key, mixed $default = null): mixed {
        return self::read($this->attributes, $key, $default);
    }

    private static function read(
        mixed $values,
        ?string $key,
        mixed $default,
    ): mixed {
        if (!($values is dict<_, _> || $values is vec<_>))
            return self::defaultValue($default);
        if ($key is null) return $values;
        if ($values is dict<_, _> && C\contains_key($values, $key))
            return $values[$key];
        $node = $values;
        foreach (Str\split($key, '.') as $part) {
            if ($node is dict<_, _> && C\contains_key($node, $part)) {
                $node = $node[$part];
            } else if (
                ($node is vec<_> || $node is dict<_, _>) &&
                (string)(int)$part === $part &&
                C\contains_key($node, (int)$part)
            ) {
                $node = $node[(int)$part];
            } else {
                return self::defaultValue($default);
            }
        }
        return $node;
    }

    private static function defaultValue(mixed $default): mixed {
        if (!($default is \Closure)) return $default;
        /* HH_FIXME[4009] A runtime Closure is callable; Hack cannot recover its erased signature. */
        return $default();
    }

    public function getOldInput(
        ?string $key = null,
        mixed $default = null,
    ): mixed {
        return self::read($this->get('_old_input', dict[]), $key, $default);
    }

    public function hasPreviousUri(): bool {
        return $this->previousUrl() is nonnull;
    }

    public function previousUrl(): ?string {
        $url = $this->get('_previous.url');
        return $url is string ? $url : null;
    }

    public function setPreviousUrl(string $url): void {
        $this->put('_previous.url', $url);
    }

    public function previousRoute(): ?string {
        $route = $this->get('_previous.route');
        return $route is string ? $route : null;
    }

    public function setPreviousRoute(?string $route): void {
        $this->put('_previous.route', $route);
    }

    public function passwordConfirmed(): void {
        $this->put('auth.password_confirmed_at', \time());
    }

    public function hasOldInput(?string $key = null): bool {
        $value = $this->getOldInput($key);
        if ($key is nonnull) return $value is nonnull;
        return
            ($value is dict<_, _> || $value is vec<_>) && !C\is_empty($value);
    }

    public function replace(\Hacklar\SessionValues $attributes): void {
        $this->put($attributes);
    }

    public function put(SessionEntries $key, mixed $value = null): void {
        foreach (
            $key is string ? dict[$key => $value] : $key as $name => $item
        ) {
            $parts = Str\split($name, '.', 2);
            $tail = $parts[1] ?? null;
            $this->attributes[$parts[0]] = $tail is null
                ? $item
                : self::write(
                    $this->attributes[$parts[0]] ?? null,
                    $tail,
                    $item,
                );
        }
    }

    private static function write(
        mixed $values,
        string $key,
        mixed $value,
    ): SessionInput {
        $result =
            $values is dict<_, _> || $values is vec<_> ? dict($values) : dict[];
        $parts = Str\split($key, '.', 2);
        $part = $parts[0];
        $index = (int)$part;
        $head = (string)$index === $part && !C\contains_key($result, $part)
            ? $index
            : $part;
        $tail = $parts[1] ?? null;
        $item = $tail is null
            ? $value
            : self::write($result[$head] ?? null, $tail, $value);
        if ($values is vec<_> && $head is int && $head >= 0) {
            $size = C\count($values);
            if ($head === $size) {
                $values[] = $item;
                return $values;
            }
            if ($head < $size) {
                $values[$head] = $item;
                return $values;
            }
        }
        $result[$head] = $item;
        return $result;
    }

    public function remember(
        string $key,
        (function(): mixed) $callback,
    ): mixed {
        $value = $this->get($key);
        if ($value is nonnull) return $value;
        $value = $callback();
        $this->put($key, $value);
        return $value;
    }

    public function push(string $key, mixed $value): void {
        $items = $this->get($key, vec[]);
        if ($items is null || $items === false) $items = vec[];
        if (!($items is vec<_> || $items is dict<_, _>)) {
            throw new \TypeError(
                'A session value must be an array to append an item',
            );
        }
        if ($items is vec<_>) {
            $items[] = $value;
        } else {
            \array_push(inout $items, $value);
        }
        $this->put($key, $items);
    }

    public function increment(string $key, int $amount = 1): num {
        return $this->addToValue($key, $amount);
    }

    public function decrement(string $key, int $amount = 1): num {
        $offset = $amount === \PHP_INT_MIN ? -(float)$amount : -$amount;
        return $this->addToValue($key, $offset);
    }

    private function addToValue(string $key, num $amount): num {
        $current = $this->get($key, 0);
        $original = self::numericValue($current);
        $result = $original + $amount;
        if (
            $original is int &&
            $amount is int &&
            (
                ($amount > 0 && $result < $original) ||
                ($amount < 0 && $result > $original)
            )
        ) {
            // Hack wraps integer overflow while PHP promotes the result to a float.
            $result = (float)$original + (float)$amount;
        }
        $this->put($key, $result);
        return $result;
    }

    private static function numericValue(mixed $value): num {
        if ($value is num) return $value;
        if ($value is bool || $value is null) return (int)$value;
        if ($value is string) {
            $number = \HH\str_to_numeric($value);
            if ($number is nonnull) return $number;
        }
        throw new \TypeError(
            'A session value must be numeric to change its amount',
        );
    }

    public function forget(SessionKeys $keys): void {
        $this->attributes = self::withoutKeys($this->attributes, $keys);
    }

    private static function withoutKeys(
        \Hacklar\SessionValues $attributes,
        SessionKeys $keys,
    ): \Hacklar\SessionValues {
        foreach ($keys is string ? vec[$keys] : $keys as $key) {
            if (C\contains_key($attributes, $key)) {
                unset($attributes[$key]);
                continue;
            }
            $parts = Str\split($key, '.', 2);
            $head = $parts[0];
            $tail = $parts[1] ?? null;
            if ($tail is nonnull && C\contains_key($attributes, $head))
                $attributes[$head] =
                    self::removeNestedKey($attributes[$head], $tail);
        }
        return $attributes;
    }

    private static function removeNestedKey(mixed $node, string $key): mixed {
        if (!($node is dict<_, _> || $node is vec<_>)) return $node;
        $parts = Str\split($key, '.', 2);
        $part = $parts[0];
        $index = (int)$part;
        $head = $node is dict<_, _> && C\contains_key($node, $part)
            ? $part
            : ((string)$index === $part ? $index : $part);
        if (!C\contains_key($node, $head)) return $node;
        $tail = $parts[1] ?? null;
        if ($tail is null) {
            $remaining = dict($node);
            unset($remaining[$head]);
            return $remaining;
        }
        if ($node is vec<_>) {
            $position = $head as int;
            $node[$position] = self::removeNestedKey($node[$position], $tail);
        } else {
            $node[$head] = self::removeNestedKey($node[$head], $tail);
        }
        return $node;
    }
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel pull accepts a fallback for missing values. */
    public function pull(string $key, mixed $default = null): mixed {
        $value = $this->get($key, $default);
        $this->forget($key);
        return $value;
    }
    public function remove(string $key): mixed {
        return $this->pull($key);
    }

    public function flashInput(SessionInput $value): void {
        $this->flash('_old_input', $value);
    }

    public function flash(string $key, mixed $value = true): void {
        $this->put($key, $value);
        $new = $this->flashKeys('_flash.new');
        $new[] = $key;
        $this->put('_flash.new', $new);
        $this->removeFromOldFlashData(vec[$key]);
    }

    public function now(string $key, mixed $value): void {
        $this->put($key, $value);
        $old = $this->flashKeys('_flash.old');
        $old[] = $key;
        $this->put('_flash.old', $old);
    }

    public function keep(?SessionKeys $keys = null, string ...$more): void {
        $selected = $keys is vec<_>
            ? $keys
            : Vec\concat($keys is null ? vec[] : vec[$keys], $more);
        $this->mergeNewFlashes($selected);
        $this->removeFromOldFlashData($selected);
    }

    public function reflash(): void {
        $this->mergeNewFlashes($this->flashKeys('_flash.old'));
        $this->put('_flash.old', vec[]);
    }

    private function flashKeys(string $key): vec<string> {
        $value = $this->get($key);
        if (!($value is vec<_> || $value is dict<_, _>)) return vec[];
        $keys = vec[];
        foreach ($value as $item)
            if ($item is string) $keys[] = $item;
        return $keys;
    }

    protected function mergeNewFlashes(vec<string> $keys): void {
        $new = keyset($this->flashKeys('_flash.new'));
        foreach ($keys as $key)
            $new[] = $key;
        $this->put('_flash.new', vec($new));
    }

    protected function removeFromOldFlashData(vec<string> $keys): void {
        $removed = keyset($keys);
        $old = Vec\filter(
            $this->flashKeys('_flash.old'),
            $key ==> !C\contains($removed, $key),
        );
        $this->put('_flash.old', $old);
    }

    public function ageFlashData(): void {
        $this->forget($this->flashKeys('_flash.old'));
        $this->put('_flash.old', $this->flashKeys('_flash.new'));
        $this->put('_flash.new', vec[]);
    }
    public function getHandler(): SessionStore {
        return $this->handler;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's setter returns the installed handler. */
    public function setHandler(SessionStore $handler): SessionStore {
        $this->handler = $handler;
        return $handler;
    }

    public function handlerNeedsRequest(): bool {
        return $this->handler is RequestAwareSessionStore;
    }

    public function setRequestOnHandler(Request $request): void {
        $handler = $this->handler;
        if ($handler is RequestAwareSessionStore)
            $this->setHandler($handler->forRequest($request));
    }

    public function getName(): string {
        return $this->name;
    }

    public function setName(string $name): void {
        invariant(
            Regex\matches($name, re'/^[A-Za-z0-9!#$%&\x27*+.^_\x60|~-]+$/D'),
            'Invalid session cookie name',
        );
        $this->name = $name;
    }

    public function id(): string {
        return $this->getId();
    }

    public function getId(): string {
        return $this->sessionId;
    }

    public function setId(?string $id): void {
        $this->sessionId = $id is nonnull && $this->isValidId($id)
            ? $id
            : $this->generateSessionId();
    }

    public function isValidId(?string $id): bool {
        return self::acceptsCookieId($id);
    }

    public static function acceptsCookieId(?string $id): bool {
        return $id is nonnull && Regex\matches($id, re'/^[a-f0-9]{64}$/D');
    }

    protected function generateSessionId(): string {
        return \bin2hex(SecureRandom\string(32)) as string;
    }

    public function token(): ?string {
        $token = $this->get('_token');
        return $token is string ? $token : null;
    }

    public function regenerateToken(): void {
        $this->put('_token', $this->generateSessionId());
    }

    public function migrate(bool $destroy = false): bool {
        if ($destroy) $this->destroyed[] = self::storageId($this->sessionId);
        $this->setId(null);
        return true;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Callers may destroy the previous session. */
    public function regenerate(bool $destroy = false): void {
        $this->migrate($destroy);
        $this->regenerateToken();
    }

    public function flush(): void {
        $this->attributes = dict[];
    }

    public function invalidate(): void {
        $this->flush();
        $this->migrate(true);
    }

    // The cookies go out with the configured scope; $expires is the session
    // cookie's Expires time, or 0 for a browser-session cookie.
    public async function save(
        ?Response $response = null,
        bool $persist = true,
        SessionCookieOptions $options = shape(),
        int $expires = 0,
    ): Awaitable<void> {
        $name = $this->name;
        $id = $this->sessionId;
        if ($persist) await $this->saveAttributes($response);
        if ($response is null) return;
        $make = (string $name, ?string $value) ==> self::cookie(
            $name,
            $value,
            $value is null ? 1 : $expires,
            $options,
        );
        $cookie = $make($name, $id);
        $handler = $this->handler;
        $payloads = $persist && $handler is CookieSessionHandler
            ? $handler->takeCookies($make)
            : vec[];
        $response->withCookies(Vec\concat(vec[$cookie], $payloads));
        $response->headers['Cache-Control'] = 'private, no-store';
    }

    private static function cookie(
        string $name,
        ?string $value,
        int $expires,
        SessionCookieOptions $options,
    ): Cookie {
        return new Cookie(
            $name,
            $value,
            $expires,
            $options['path'] ?? '/',
            $options['domain'] ?? null,
            $options['secure'] ?? null,
            $options['http_only'] ?? true,
            false,
            Shapes::keyExists($options, 'same_site')
                ? $options['same_site']
                : Cookie::SAMESITE_LAX,
            $options['partitioned'] ?? false,
        );
    }

    private async function saveAttributes(
        ?Response $response,
    ): Awaitable<void> {
        $saved = clone $this;
        if (
            $response is nonnull &&
            $response->status === 409 &&
            ($response->headers['X-Inertia-Location'] ?? null) is nonnull
        ) $saved->reflash();
        $saved->ageFlashData();
        $entry = $saved->pack();
        $written = self::storageId($saved->sessionId);
        foreach ($saved->destroyed as $id) {
            if ($id !== $written) await $this->handler->destroy($id);
        }
        await $this->handler->write($written, $entry, $this->ttl);
        foreach ($saved->destroyed as $id)
            unset($this->destroyed[$id]);
        $this->attributes = $saved->attributes;
        $this->started = false;
    }
}
