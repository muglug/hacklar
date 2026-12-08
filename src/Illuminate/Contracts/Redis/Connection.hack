namespace Illuminate\Contracts\Redis;

/**
 * Laravel's Illuminate\Contracts\Redis\Connection. Redis I/O is async, and
 * command() takes the whole command as a vec, method first, rather than
 * Laravel's ($method, $parameters).
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract for application connections. */
interface Connection {
    // Subscribe to a set of given channels for messages.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function subscribe(
        vec<string> $channels,
        (function(string, string): Awaitable<void>) $callback,
    ): Awaitable<void>;

    // Subscribe to a set of given channels with wildcards.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function psubscribe(
        vec<string> $channels,
        (function(string, string): Awaitable<void>) $callback,
    ): Awaitable<void>;

    // Run a command against the Redis database.
    public function command(vec<string> $args): Awaitable<\Hacklar\RedisScalar>;
}
