namespace Illuminate\Session;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type HackCompat\Session\{
    RequestAwareSessionHandler,
    SessionHandlerInterface,
};
use type Illuminate\Http\Request;
use type Illuminate\Support\{MessageBag, Uri, ViewErrorBag};
use type Hacklar\{SessionSerialization, SessionValues};

case type SessionKeys = string | vec<string>;
case type SessionEntries = string | \Hacklar\SessionValues;
case type SessionInput = vec<mixed> | dict<arraykey, mixed>;

/* HAKANA_IGNORE[MissingFinalOrAbstract] The encrypted store specializes serialization hooks. */
class Store implements \Illuminate\Contracts\Session\Session {
    // The session cookie's default name; Laravel's comes from config.
    const string COOKIE = '__Host-lara-data';
    // The number of characters in a session ID.
    const int SESSION_ID_LENGTH = 40;
    protected SessionValues $attributes = dict[];
    protected bool $started = false;
    protected string $name = self::COOKIE;
    protected string $id = '';
    // Whether the last read found stored data.
    private bool $loaded = false;

    public function __construct(
        string $name,
        protected SessionHandlerInterface $handler,
        ?string $id = null,
        protected SessionSerialization $serialization =
            SessionSerialization::PHP,
    ) {
        $this->setName($name);
        $this->setId($id);
    }

    // Opens the session the request's cookie names, as Laravel's
    // StartSession::getSession and startSession do together.
    public static async function open(
        SessionHandlerInterface $handler,
        Request $request,
        string $name = self::COOKIE,
        SessionSerialization $serialization = SessionSerialization::PHP,
    ): Awaitable<Store> {
        $session = new Store($name, $handler, null, $serialization);
        $session->setId($request->cookies[$name] ?? null);
        await $session->startForRequest($request);
        return $session;
    }

    // Binds the handler to the request and starts the session. Unlike
    // Laravel, an ID the handler has no data for is replaced, so a client
    // cannot choose the ID of a new session.
    public async function startForRequest(Request $request): Awaitable<void> {
        $this->setRequestOnHandler($request);
        $id = $request->cookies[$this->name] ?? null;
        if ($id !== $this->id) {
            $this->finishStarting();
            return;
        }
        await $this->start();
        if (!$this->loaded) {
            $this->setExists(false);
            $this->setId(null);
        }
    }

    // Start the session, reading the data from a handler.
    public async function start(): Awaitable<bool> {
        await $this->loadSession();
        return $this->finishStarting();
    }

    private function finishStarting(): bool {
        if (!$this->has('_token')) $this->regenerateToken();
        $this->started = true;
        return true;
    }

    // Load the session data from the handler.
    protected async function loadSession(): Awaitable<void> {
        $this->attributes =
            Dict\merge($this->attributes, await $this->readFromHandler());
        $this->marshalErrorBag();
    }

    // Read the session data from the handler. Both serialization modes
    // read data stored in either format.
    protected async function readFromHandler(): Awaitable<SessionValues> {
        $data = await $this->handler->read($this->getId());
        $this->loaded = $data !== '';
        if ($data === '') return dict[];
        $contents = $this->prepareForUnserialize($data);
        $decoded =
            Str\starts_with($contents, '{') || Str\starts_with($contents, '[')
                ? \json_decode($contents, true, 512, \JSON_FB_HACK_ARRAYS)
                : \unserialize($contents);
        return self::values($decoded);
    }

    // Prepare the raw string data from the session for unserialization.
    protected function prepareForUnserialize(string $data): string {
        return $data;
    }

    // Turn the JSON-serialized error bag into a ViewErrorBag.
    protected function marshalErrorBag(): void {
        if (
            $this->serialization !== SessionSerialization::JSON ||
            $this->missing('errors')
        ) return;
        $errors = $this->get('errors');
        if (!($errors is dict<_, _> || $errors is vec<_>)) return;
        $errorBag = new ViewErrorBag();
        foreach ($errors as $key => $value) {
            if (!($value is dict<_, _>)) continue;
            $messages = $value['messages'] ?? dict[];
            $messageBag = new MessageBag(
                $messages is dict<_, _> || $messages is vec<_>
                    ? dict($messages)
                    : dict[],
            );
            $format = $value['format'] ?? null;
            if ($format is string) $messageBag->setFormat($format);
            $errorBag->put((string)$key, $messageBag);
        }
        $this->put('errors', $errorBag);
    }

    // Save the session data to storage.
    public async function save(): Awaitable<void> {
        $this->ageFlashData();
        $this->prepareErrorBagForSerialization();
        $this->loaded = true;
        await $this->handler->write(
            $this->getId(),
            $this->prepareForStorage($this->serializeAttributes()),
        );
        $this->started = false;
    }

    // Laravel encodes JSON with JSON_INVALID_UTF8_SUBSTITUTE, which HHVM
    // lacks, so invalid UTF-8 is replaced before encoding. Other encoding
    // errors throw instead of writing an empty session.
    private function serializeAttributes(): string {
        if ($this->serialization === SessionSerialization::PHP)
            return \serialize($this->attributes);
        $error = null;
        $contents = \json_encode_with_error(
            self::substituteInvalidUtf8($this->attributes),
            inout $error,
        );
        if ($error is nonnull || !($contents is string))
            throw new \UnexpectedValueException(
                'Unable to encode session attributes',
            );
        return $contents;
    }

    private static function substituteInvalidUtf8(mixed $value): mixed {
        if ($value is string) {
            if (\mb_check_encoding($value, 'UTF-8')) return $value;
            return Regex\replace_with(
                $value,
                re'/(?:[\x00-\x7F]|[\xC2-\xDF][\x80-\xBF]|\xE0[\xA0-\xBF][\x80-\xBF]|[\xE1-\xEC\xEE\xEF][\x80-\xBF]{2}|\xED[\x80-\x9F][\x80-\xBF]|\xF0[\x90-\xBF][\x80-\xBF]{2}|[\xF1-\xF3][\x80-\xBF]{3}|\xF4[\x80-\x8F][\x80-\xBF]{2})|./s',
                $match ==> \mb_check_encoding($match[0], 'UTF-8')
                    ? $match[0]
                    : "\u{FFFD}",
            );
        }
        if (
            $value is vec<_>
        ) return Vec\map($value, $item ==> self::substituteInvalidUtf8($item));
        if ($value is dict<_, _>) {
            $result = dict[];
            foreach ($value as $key => $item)
                $result[
                    $key is string
                        ? self::substituteInvalidUtf8($key) as string
                        : $key
                ] = self::substituteInvalidUtf8($item);
            return $result;
        }
        return $value;
    }

    // Prepare the ViewErrorBag instance for JSON serialization.
    protected function prepareErrorBagForSerialization(): void {
        if ($this->serialization !== SessionSerialization::JSON) return;
        $bag = $this->attributes['errors'] ?? null;
        if (!($bag is ViewErrorBag)) return;
        $errors = dict[];
        foreach ($bag->getBags() as $key => $value) {
            $errors[$key] = dict[
                'format' => $value->getFormat(),
                'messages' => $value->getMessages(),
            ];
        }
        $this->attributes['errors'] = $errors;
    }

    // Prepare the serialized session data for storage.
    protected function prepareForStorage(string $data): string {
        return $data;
    }

    private static function values(mixed $source): SessionValues {
        $result = dict[];
        if ($source is dict<_, _> || $source is vec<_>) {
            foreach ($source as $key => $value)
                $result[(string)$key] = $value;
        }
        return $result;
    }

    // Get the session cache instance: a repository over this session's
    // items, where Laravel resolves the "session" cache store for the
    // current request's session.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function cache(): \Illuminate\Cache\Repository {
        return new \Illuminate\Cache\Repository(
            new \Illuminate\Cache\SessionStore($this),
        );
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
    public function flush(): void {
        $this->attributes = dict[];
    }

    public function invalidate(): Awaitable<bool> {
        $this->flush();
        return $this->migrate(true);
    }

    // Generate a new session identifier. Destroying the old session goes
    // through the async handler, so this returns an awaitable.
    public async function regenerate(bool $destroy = false): Awaitable<bool> {
        $migrated = await $this->migrate($destroy);
        $this->regenerateToken();
        return $migrated;
    }

    // Generate a new session ID for the session.
    public async function migrate(bool $destroy = false): Awaitable<bool> {
        if ($destroy) await $this->handler->destroy($this->getId());
        $this->setExists(false);
        $this->setId($this->generateSessionId());
        return true;
    }

    public function isStarted(): bool {
        return $this->started;
    }

    public function getName(): string {
        return $this->name;
    }

    // Laravel accepts any name; here it must be a valid cookie name.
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
        return $this->id;
    }

    public function setId(?string $id): void {
        $this->id = $this->isValidId($id)
            ? ($id as nonnull)
            : $this->generateSessionId();
    }

    // Determine if this is a valid session ID.
    public function isValidId(?string $id): bool {
        return self::acceptsCookieId($id);
    }

    // Whether $id has the shape of a session ID, for callers that check a
    // cookie before opening its session.
    public static function acceptsCookieId(?string $id): bool {
        return $id is nonnull &&
            Str\length($id) === self::SESSION_ID_LENGTH &&
            \ctype_alnum($id);
    }

    // Get a new, random session ID.
    protected function generateSessionId(): string {
        return \Illuminate\Support\Str::random(self::SESSION_ID_LENGTH);
    }

    // Set the existence of the session on the handler if applicable.
    public function setExists(bool $value): void {
        $handler = $this->handler;
        if ($handler is ExistenceAwareInterface) $handler->setExists($value);
    }

    public function token(): ?string {
        $token = $this->get('_token');
        return $token is string ? $token : null;
    }

    public function regenerateToken(): void {
        $this->put('_token', \Illuminate\Support\Str::random(40));
    }

    public function hasPreviousUri(): bool {
        return $this->previousUrl() is nonnull;
    }

    // Get the previous URL from the session as a URI instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function previousUri(): Uri {
        $previousUrl = $this->previousUrl();
        if ($previousUrl is nonnull && $previousUrl !== '')
            return Uri::of($previousUrl);
        throw new \RuntimeException(
            'Unable to generate URI instance for previous URL. No previous URL detected.',
        );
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

    public function getHandler(): SessionHandlerInterface {
        return $this->handler;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's setter returns the installed handler. */
    public function setHandler(
        SessionHandlerInterface $handler,
    ): SessionHandlerInterface {
        $this->handler = $handler;
        return $handler;
    }

    // Determine if the session handler needs a request.
    public function handlerNeedsRequest(): bool {
        return $this->handler is CookieSessionHandler;
    }

    // Laravel sets the request on the cookie handler; here every
    // request-aware handler is replaced by a copy bound to the request,
    // as the manager shares handlers between concurrent requests.
    public function setRequestOnHandler(Request $request): void {
        $handler = $this->handler;
        if ($handler is RequestAwareSessionHandler)
            $this->setHandler($handler->forRequest($request));
    }
}
