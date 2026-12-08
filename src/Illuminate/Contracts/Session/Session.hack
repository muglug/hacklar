namespace Illuminate\Contracts\Session;

use type HackCompat\Session\SessionHandlerInterface;
use type Illuminate\Session\{SessionEntries, SessionKeys};

/**
 * Laravel's session contract, which Illuminate\Session\Store implements.
 * start, save, invalidate, regenerate and migrate return awaitables, as
 * session handlers read and write asynchronously; exists and has take
 * further keys as variadic strings.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's session contract. */
interface Session {
    // Get the name of the session.
    public function getName(): string;

    // Set the name of the session.
    public function setName(string $name): void;

    // Get the current session ID.
    public function getId(): string;

    // Set the session ID.
    public function setId(?string $id): void;

    // Start the session, reading the data from a handler.
    public function start(): Awaitable<bool>;

    // Save the session data to storage.
    public function save(): Awaitable<void>;

    // Get all of the session data.
    public function all(): \Hacklar\SessionValues;

    // Checks if a key exists.
    public function exists(SessionKeys $key, string ...$more): bool;

    // Checks if a key is present and not null.
    public function has(SessionKeys $key, string ...$more): bool;

    // Get an item from the session.
    public function get(string $key, mixed $default = null): mixed;

    // Get the value of a given key and then forget it.
    public function pull(string $key, mixed $default = null): mixed;

    // Put a key / value pair or array of key / value pairs in the session.
    public function put(SessionEntries $key, mixed $value = null): void;

    // Flash a key / value pair to the session.
    public function flash(string $key, mixed $value = true): void;

    // Get the CSRF token value.
    public function token(): ?string;

    // Regenerate the CSRF token value.
    public function regenerateToken(): void;

    // Remove an item from the session, returning its value.
    public function remove(string $key): mixed;

    // Remove one or many items from the session.
    public function forget(SessionKeys $keys): void;

    // Remove all of the items from the session.
    public function flush(): void;

    // Flush the session data and regenerate the ID.
    public function invalidate(): Awaitable<bool>;

    // Generate a new session identifier.
    public function regenerate(bool $destroy = false): Awaitable<bool>;

    // Generate a new session ID for the session.
    public function migrate(bool $destroy = false): Awaitable<bool>;

    // Determine if the session has been started.
    public function isStarted(): bool;

    // Get the previous URL from the session.
    public function previousUrl(): ?string;

    // Set the "previous" URL in the session.
    public function setPreviousUrl(string $url): void;

    // Get the session handler instance.
    public function getHandler(): SessionHandlerInterface;

    // Determine if the session handler needs a request.
    public function handlerNeedsRequest(): bool;

    // Set the request on the handler instance.
    public function setRequestOnHandler(
        \Illuminate\Http\Request $request,
    ): void;
}
