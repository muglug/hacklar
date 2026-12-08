namespace Illuminate\Contracts\Cache;

/**
 * Laravel's Illuminate\Contracts\Cache\Lock. Lock I/O is async, so each
 * method returns an Awaitable. Laravel's get() and block() take an
 * optional callback and return true when there is none; here acquire()
 * covers the callback-less form, so the callbacks are required and typed.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract for application implementations. */
interface Lock {
    // Attempt to acquire the lock, running the callback and releasing the
    // lock when acquired.
    public function get<T>((function(): Awaitable<T>) $callback): Awaitable<?T>;

    // Attempt to acquire the lock for the given number of seconds, then run
    // the callback and release the lock.
    public function block<T>(
        int $seconds,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T>;

    // Release the lock.
    public function release(): Awaitable<bool>;

    // Returns the current owner of the lock.
    public function owner(): string;

    // Releases this lock in disregard of ownership.
    public function forceRelease(): Awaitable<void>;
}
