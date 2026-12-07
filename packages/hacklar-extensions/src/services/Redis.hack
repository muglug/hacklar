namespace Hacklar;

use namespace HH\Lib\{C, Regex, Str, TCP, Unix};
case type RedisScalar = string | int | null;
case type RedisReply = \Hacklar\RedisScalar | vec<mixed>;

// Each command owns its socket, so concurrent callers cannot consume another
// command's reply. Writes are never retried after an ambiguous network error.
final class Redis {
    const int TIMEOUT_NS = 5000000000;
    private ?\Hacklar\RedisCluster $topology = null;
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
    ): \Hacklar\Redis {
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
        return new \Hacklar\Redis(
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
    ): \Hacklar\Redis {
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

    public async function request(
        vec<string> $args,
    ): Awaitable<\Hacklar\RedisReply> {
        $cluster = $this->topology;
        if ($cluster is nonnull) return await $cluster->request($args);
        $connection = await $this->dedicated();
        try {
            return await $connection->request($args, $this->responseTimeout);
        } finally {
            $connection->close();
        }
    }

    public async function dedicated(
        ?string $key = null,
    ): Awaitable<\Illuminate\Redis\Connections\Connection> {
        $cluster = $this->topology;
        if ($cluster is null)
            return await $this->open(tuple($this->host, $this->port));
        if ($key is nonnull) return await $cluster->dedicated($key);
        list($_, $connection) = await $cluster->open();
        return $connection;
    }

    private async function open(
        \Hacklar\RedisNode $node,
    ): Awaitable<\Illuminate\Redis\Connections\Connection> {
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
        $connection = new \Illuminate\Redis\Connections\Connection($socket);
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
        $connection = await $this->dedicated();
        try {
            return await $connection->pipeline(
                $commands,
                $transaction,
                $this->responseTimeout,
            );
        } finally {
            $connection->close();
        }
    }

    public async function publish(
        string $channel,
        string $payload,
    ): Awaitable<int> {
        return (await $this->command(vec['PUBLISH', $channel, $payload]))
            as int;
    }

    public async function subscribe(
        vec<string> $names,
        bool $patterns = false,
    ): Awaitable<\Hacklar\RedisSubscription> {
        invariant(
            !C\is_empty($names),
            'Expected at least one Redis channel or pattern',
        );
        $names = vec(keyset($names));
        $connect = async () ==> {
            $connection = await $this->dedicated();
            try {
                await $connection->openSubscription(
                    $names,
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
