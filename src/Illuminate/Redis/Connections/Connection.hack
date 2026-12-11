namespace Illuminate\Redis\Connections;

use namespace HH\Lib\{C, Regex, Str, TCP, Unix};

// A Redis command event: Laravel's CommandExecuted or CommandFailed.
case type RedisCommandEvent = \Illuminate\Redis\Events\CommandExecuted
    | \Illuminate\Redis\Events\CommandFailed;

/**
 * Laravel's Illuminate\Redis\Connections\Connection, over a native RESP
 * client rather than phpredis or Predis: one class for single servers,
 * clusters (cluster()), TCP, Unix sockets and TLS. Each command holds its
 * socket (HackCompat\Redis\RespConnection) until its reply is read, so
 * concurrent callers cannot consume another command's reply. On a single
 * server a socket that finished cleanly goes back to a small idle pool for
 * the next command: HHVM does not release the descriptor of a socket from
 * TCP\connect_async when it is closed, so a socket per command runs out of
 * descriptors. An idle socket the server has since closed is dropped
 * before it is written to, so commands after CLIENT KILL or an idle
 * timeout open a new one. Writes are never retried after an ambiguous
 * network error.
 *
 * Laravel's command($method, $parameters) is one typed entry point here:
 * command() and request() take the whole command as a vec, method first.
 * Its __call forwarding to phpredis is the RedisCommands trait, typed
 * methods with phpredis' names that bin/redis-commands generates; they
 * prefix key arguments as phpredis' OPT_PREFIX does. Laravel's
 * createSubscription($channels, $callback, $method) returns the
 * subscription instead of looping on a callback; subscribe() and
 * psubscribe() loop as Laravel's do. client() returns the connection
 * itself, since there is no separate client object.
 */
final class Connection implements \Illuminate\Contracts\Redis\Connection {
    use \HackCompat\Redis\RedisCommands;

    const int TIMEOUT_NS = 5000000000;
    const int IDLE_SOCKETS = 8;
    private ?\Hacklar\RedisCluster $topology = null;
    // Sockets that finished their last command cleanly.
    private \HH\Lib\Ref<vec<\HackCompat\Redis\RespConnection>> $idle;
    // The Redis connection name.
    protected ?string $name = null;
    // The event dispatcher instance.
    protected ?\Illuminate\Events\Dispatcher<RedisCommandEvent> $events = null;
    public function __construct(
        private string $host,
        private int $port,
        private string $password,
        private string $username,
        private int $database,
        private string $prefix,
        private ?string $unix = null,
        private int $connectTimeout = self::TIMEOUT_NS,
        private int $responseTimeout = self::TIMEOUT_NS,
        private string $clientName = '',
        private bool $tls = false,
        private ?string $caFile = null,
    ) {
        $this->idle = new \HH\Lib\Ref(vec[]);
        invariant(
            $database >= 0 &&
                $port > 0 &&
                $port <= 65535 &&
                $connectTimeout > 0 &&
                $responseTimeout > 0,
            'Invalid Redis connection settings',
        );
        invariant(
            $username === '' || $password !== '',
            'Redis username requires password',
        );
        invariant(!$tls || $unix is null, 'Redis TLS needs a TCP address');
        invariant(
            $caFile is null ||
                (
                    $tls &&
                    Str\starts_with($caFile, '/') &&
                    !Str\contains($caFile, "\0")
                ),
            'Redis ca_file needs an absolute path on a rediss connection',
        );
    }

    public static function fromUrl(
        string $url,
        int $database = 0,
        string $prefix = 'larahack:',
    ): Connection {
        $parts = self::urlParts($url);
        $scheme = $parts['scheme'] ?? '';
        $unix = $scheme === 'unix';
        $tls = $scheme === 'rediss';
        invariant(
            $scheme === 'redis' || $tls || $unix,
            'Expected a redis://, rediss:// or unix:// URL',
        );
        invariant(
            !C\contains_key($parts, 'fragment'),
            'Unexpected Redis URL fragment',
        );

        $host = Str\trim(($parts['host'] ?? '') as string, '[]');
        $path = \rawurldecode(($parts['path'] ?? '') as string);
        invariant(
            $unix ? $host === '' && Str\starts_with($path, '/') : $host !== '',
            'Invalid Redis URL address',
        );
        if (!$unix && $path !== '' && $path !== '/') {
            $configured = Str\strip_prefix($path, '/');
            invariant(
                (string)(int)$configured === $configured &&
                    (int)$configured >= 0,
                'Invalid Redis URL database',
            );
            $database = (int)$configured;
        }
        $query = dict[];
        foreach (Str\split(($parts['query'] ?? '') as string, '&') as $field) {
            if ($field === '') continue;
            $pair = Str\split($field, '=', 2);
            $key = \rawurldecode($pair[0]);
            invariant(
                C\contains(
                    keyset[
                        'connect_timeout',
                        'read_timeout',
                        'db',
                        'username',
                        'password',
                        'client_name',
                        'ca_file',
                    ],
                    $key,
                ) &&
                    !C\contains_key($query, $key) &&
                    C\count($pair) === 2,
                'Unknown, repeated or missing Redis URL option',
            );
            $query[$key] = \rawurldecode($pair[1]);
        }
        if (C\contains_key($query, 'db')) {
            $configured = $query['db'];
            invariant(
                (string)(int)$configured === $configured &&
                    (int)$configured >= 0,
                'Invalid Redis URL database',
            );
            $database = (int)$configured;
        }
        return new Connection(
            $host,
            ($parts['port'] ?? 6379) as int,
            $query['password'] ??
                \rawurldecode(($parts['pass'] ?? '') as string),
            $query['username'] ??
                \rawurldecode(($parts['user'] ?? '') as string),
            $database,
            $prefix,
            $unix ? $path : null,
            self::duration($query['connect_timeout'] ?? '5s'),
            self::duration($query['read_timeout'] ?? '5s'),
            $query['client_name'] ?? '',
            $tls,
            $query['ca_file'] ?? null,
        );
    }

    public static function cluster(
        vec<string> $urls,
        string $prefix,
    ): Connection {
        $connection = self::fromUrl(C\firstx($urls), 0, $prefix);
        $nodes = vec[];
        foreach ($urls as $url) {
            $seed = self::fromUrl($url);
            invariant(
                $seed->unix is null && $seed->database === 0,
                'Redis Cluster needs TCP and database 0',
            );
            invariant(
                $seed->tls === $connection->tls &&
                    $seed->caFile === $connection->caFile,
                'Redis Cluster seeds must use the same TLS settings',
            );
            $nodes[] = tuple($seed->host, $seed->port);
        }
        $connection->topology = new \Hacklar\RedisCluster(
            $nodes,
            $node ==> $connection->open($node),
            $connection->responseTimeout,
        );
        return $connection;
    }

    private static function urlParts(string $url): dict<arraykey, mixed> {
        if (Str\starts_with($url, 'unix:///')) {
            // Native URL parsing reserves hostless URLs for the file scheme.
            $substitute = 'file://'.Str\strip_prefix($url, 'unix://');
            $parts = self::parseUrl($substitute);
            $parts['scheme'] = 'unix';
            return $parts;
        }
        return self::parseUrl($url);
    }

    private static function parseUrl(string $url): dict<arraykey, mixed> {
        return \parse_url($url) as dict<_, _>;
    }

    private static function duration(string $value): int {
        $match = Regex\first_match($value, re'/^([1-9][0-9]{0,8})(ms|s|)$/D');
        invariant($match is nonnull, 'Invalid Redis connection timeout');
        return (int)$match[1] * ($match[2] === 'ms' ? 1000000 : 1000000000);
    }

    public function key(string $store, string $name): string {
        return $this->prefix.$store.':'.$name;
    }

    // Whether commands are routed across a Redis Cluster.
    public function isCluster(): bool {
        return $this->topology is nonnull;
    }

    // The key with this connection's prefix, as phpredis' OPT_PREFIX
    // applies it to every command.
    public function prefixed(string $key): string {
        return $this->prefix.$key;
    }

    public async function command(
        vec<string> $args,
    ): Awaitable<\Hacklar\RedisScalar> {
        $result = await $this->request($args);
        invariant(!($result is vec<_>), 'Expected scalar Redis reply');
        return $result;
    }

    // Run a command against the Redis database, dispatching
    // CommandExecuted or CommandFailed when there is a dispatcher.
    public async function request(
        vec<string> $args,
    ): Awaitable<\Hacklar\RedisReply> {
        $events = $this->events;
        if ($events is null) return await $this->send($args);
        $start = (float)\microtime(true);
        $method = $args[0] ?? '';
        $parameters = \HH\Lib\Vec\drop($args, 1);
        try {
            $result = await $this->send($args);
        } catch (\Throwable $e) {
            await $this->event(
                new \Illuminate\Redis\Events\CommandFailed(
                    $method,
                    $this->parseParametersForEvent($parameters),
                    $e,
                    $this,
                ),
            );
            throw $e;
        }
        $time =
            \HH\Lib\Math\round(((float)\microtime(true) - $start) * 1000.0, 2);
        await $this->event(new \Illuminate\Redis\Events\CommandExecuted(
            $method,
            $this->parseParametersForEvent($parameters),
            $time,
            $this,
        ));
        return $result;
    }

    private async function send(
        vec<string> $args,
    ): Awaitable<\Hacklar\RedisReply> {
        $cluster = $this->topology;
        if ($cluster is nonnull) return await $cluster->request($args);
        $connection = await $this->acquire();
        try {
            $reply = await $connection->request($args, $this->responseTimeout);
        } catch (\Throwable $error) {
            $this->release($connection);
            throw $error;
        }
        $this->release($connection);
        return $reply;
    }

    // An idle socket, or a new one when none is idle.
    private async function acquire(
    ): Awaitable<\HackCompat\Redis\RespConnection> {
        $idle = $this->idle->value;
        while (!C\is_empty($idle)) {
            $connection = C\lastx($idle);
            $idle = \HH\Lib\Vec\take($idle, C\count($idle) - 1);
            $this->idle->value = $idle;
            if ($connection->isIdleOpen()) return $connection;
        }
        return await $this->open(tuple($this->host, $this->port));
    }

    // Returns a socket to the idle pool, or closes it when it failed or
    // the pool is full.
    private function release(
        \HackCompat\Redis\RespConnection $connection,
    ): void {
        if ($connection->isClosed()) return;
        if (C\count($this->idle->value) >= self::IDLE_SOCKETS) {
            $connection->close();
            return;
        }
        $this->idle->value[] = $connection;
    }

    public async function dedicated(
        ?string $key = null,
    ): Awaitable<\HackCompat\Redis\RespConnection> {
        $cluster = $this->topology;
        if ($cluster is null)
            return await $this->open(tuple($this->host, $this->port));
        if ($key is nonnull) return await $cluster->dedicated($key);
        list($_, $connection) = await $cluster->open();
        return $connection;
    }

    private async function open(
        \Hacklar\RedisNode $node,
    ): Awaitable<\HackCompat\Redis\RespConnection> {
        $unix = $this->unix;
        if ($this->tls)
            $socket = await \Hacklar\RedisTlsStream::connect(
                $node[0],
                $node[1],
                $this->caFile,
                $this->connectTimeout,
            );
        else if ($unix is null)
            $socket = await TCP\connect_async(
                $node[0],
                $node[1],
                shape('timeout_ns' => $this->connectTimeout),
            );
        else
            $socket = await Unix\connect_async(
                $unix,
                shape('timeout_ns' => $this->connectTimeout),
            );
        $connection = new \HackCompat\Redis\RespConnection($socket);
        try {
            if ($this->password !== '') {
                $auth = $this->username === ''
                    ? vec['AUTH', $this->password]
                    : vec['AUTH', $this->username, $this->password];
                invariant(
                    await $connection->request(
                        $auth,
                        $this->responseTimeout,
                    ) ===
                        'OK',
                    'Redis AUTH failed',
                );
            }
            if ($this->database !== 0)
                invariant(
                    await $connection->request(
                        vec['SELECT', (string)$this->database],
                        $this->responseTimeout,
                    ) ===
                        'OK',
                    'Redis SELECT failed',
                );
            if ($this->clientName !== '')
                invariant(
                    await $connection->request(
                        vec['CLIENT', 'SETNAME', $this->clientName],
                        $this->responseTimeout,
                    ) ===
                        'OK',
                    'Redis rejected the client name',
                );
            return $connection;
        } catch (\Throwable $error) {
            $connection->close();
            throw $error;
        }
    }

    public async function pipeline(
        vec<vec<string>> $commands,
        bool $transaction = false,
    ): Awaitable<vec<\Hacklar\RedisReply>> {
        $cluster = $this->topology;
        if ($cluster is nonnull)
            return await $cluster->pipeline($commands, $transaction);
        $connection = await $this->acquire();
        try {
            $replies = await $connection->pipeline(
                $commands,
                $transaction,
                $this->responseTimeout,
            );
        } catch (\Throwable $error) {
            $this->release($connection);
            throw $error;
        }
        $this->release($connection);
        return $replies;
    }

    public async function publish(
        string $channel,
        string $message,
    ): Awaitable<int> {
        return (await $this->command(vec['PUBLISH', $channel, $message]))
            as int;
    }

    // Subscribe to a set of given channels for messages, calling the
    // callback with each message and its channel until the subscription
    // closes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function subscribe(
        vec<string> $channels,
        (function(string, string): Awaitable<void>) $callback,
    ): Awaitable<void> {
        await $this->listenOn(
            await $this->createSubscription($channels),
            $callback,
        );
    }

    // Subscribe to a set of given channels with wildcards.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function psubscribe(
        vec<string> $channels,
        (function(string, string): Awaitable<void>) $callback,
    ): Awaitable<void> {
        await $this->listenOn(
            await $this->createSubscription($channels, true),
            $callback,
        );
    }

    private async function listenOn(
        \Hacklar\RedisSubscription $subscription,
        (function(string, string): Awaitable<void>) $callback,
    ): Awaitable<void> {
        try {
            while (true) {
                $message = await $subscription->next();
                if ($message is null) return;
                await $callback($message['payload'], $message['channel']);
            }
        } finally {
            $subscription->close();
        }
    }

    // Get a ConcurrencyLimiter for the given name.
    public function funnel(
        string $name,
    ): \Illuminate\Redis\Limiters\ConcurrencyLimiterBuilder {
        return new \Illuminate\Redis\Limiters\ConcurrencyLimiterBuilder(
            $this,
            $name,
        );
    }

    // Throttle a callback for a maximum number of executions over a given
    // duration.
    public function throttle(
        string $name,
    ): \Illuminate\Redis\Limiters\DurationLimiterBuilder {
        return
            new \Illuminate\Redis\Limiters\DurationLimiterBuilder($this, $name);
    }

    // Get the underlying Redis client: the connection itself.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function client(): this {
        return $this;
    }

    // Format the given parameters for the event.
    protected function parseParametersForEvent(
        vec<string> $parameters,
    ): vec<string> {
        return $parameters;
    }

    // Fire the given event if possible.
    protected async function event(RedisCommandEvent $event): Awaitable<void> {
        await $this->events?->dispatch($event);
    }

    // Register a Redis command listener with the connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function listen(
        (function(
            \Illuminate\Redis\Events\CommandExecuted,
        ): Awaitable<void>) $callback,
    ): void {
        $this->events?->listen(async $event ==> {
            if ($event is \Illuminate\Redis\Events\CommandExecuted)
                await $callback($event);
            return null;
        });
    }

    // Register a Redis command failure listener with the connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function listenForFailures(
        (function(
            \Illuminate\Redis\Events\CommandFailed,
        ): Awaitable<void>) $callback,
    ): void {
        $this->events?->listen(async $event ==> {
            if ($event is \Illuminate\Redis\Events\CommandFailed)
                await $callback($event);
            return null;
        });
    }

    // Get the connection name.
    public function getName(): ?string {
        return $this->name;
    }

    // Set the connections name.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setName(string $name): this {
        $this->name = $name;
        return $this;
    }

    // Get the event dispatcher used by the connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getEventDispatcher(
    ): ?\Illuminate\Events\Dispatcher<RedisCommandEvent> {
        return $this->events;
    }

    // Set the event dispatcher instance on the connection.
    public function setEventDispatcher(
        \Illuminate\Events\Dispatcher<RedisCommandEvent> $events,
    ): void {
        $this->events = $events;
    }

    // Unset the event dispatcher instance on the connection.
    public function unsetEventDispatcher(): void {
        $this->events = null;
    }

    // Determine if the given key contains a hash tag.
    public static function hasHashTag(string $key): bool {
        $open = Str\search($key, '{');
        if ($open is null) return false;
        $close = Str\search($key, '}', $open + 1);
        return $close is nonnull && $close - $open > 1;
    }

    // Open a subscription to the channels, or to patterns when $patterns
    // is true. Laravel's createSubscription takes the callback; here the
    // subscription is returned for the caller to read.
    public async function createSubscription(
        vec<string> $channels,
        bool $patterns = false,
    ): Awaitable<\Hacklar\RedisSubscription> {
        invariant(
            !C\is_empty($channels),
            'Expected at least one Redis channel or pattern',
        );
        $channels = vec(keyset($channels));
        $connect = async () ==> {
            $connection = await $this->dedicated();
            try {
                await $connection->openSubscription(
                    $channels,
                    $patterns,
                    $this->responseTimeout,
                );
                return $connection;
            } catch (\Throwable $error) {
                $connection->close();
                throw $error;
            }
        };
        $connection = await $connect();
        return new \Hacklar\RedisSubscription($connection, $connect);
    }
}
