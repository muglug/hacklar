namespace Hacklar;

use namespace HH\Lib\{C, OS, Str, Vec};
type RedisNode = (string, int);

final class RedisCluster {
    private vec<shape(
        'first' => int,
        'last' => int,
        'node' => \Hacklar\RedisNode,
    )> $ranges = vec[];
    private dict<int, \Hacklar\RedisNode> $redirects = dict[];
    private int $topologyExpires = 0;

    public function __construct(
        private vec<\Hacklar\RedisNode> $seeds,
        private (function(
            \Hacklar\RedisNode,
        ): Awaitable<\Illuminate\Redis\Connections\Connection>) $connect,
        private int $timeout,
    ) {}

    public async function open(): Awaitable<
        (\Hacklar\RedisNode, \Illuminate\Redis\Connections\Connection),
    > {
        $failure = null;
        $nodes = Vec\concat(
            $this->seeds,
            Vec\map($this->ranges, $range ==> $range['node']),
        );
        $attempted = keyset[];
        foreach ($nodes as $seed) {
            $address = $seed[0].':'.(string)$seed[1];
            if (C\contains($attempted, $address)) continue;
            $attempted[] = $address;
            try {
                return tuple($seed, await ($this->connect)($seed));
            } catch (OS\ErrnoException $error) {
                $failure = $error;
            }
        }
        invariant($failure is nonnull, 'No Redis Cluster seed nodes');
        throw $failure;
    }

    public async function request(
        vec<string> $args,
    ): Awaitable<\Hacklar\RedisReply> {
        list($node, $connection) = await $this->open();
        $seed = $node;
        $asking = false;
        try {
            try {
                $slot = await $this->commandSlot($connection, $args);
                if ($slot is nonnull)
                    $node = await $this->owner($seed, $connection, $slot);
            } catch (\Hacklar\RedisCommandError $error) {
                // A restricted ACL may allow application commands without metadata.
                if (!Str\starts_with($error->reply, 'NOPERM ')) throw $error;
            }
            if ($node !== $seed) {
                try {
                    $target = await ($this->connect)($node);
                } catch (OS\ErrnoException $_) {
                    // The cached primary may have failed over. The seed can redirect.
                    $target = $connection;
                    $node = $seed;
                    $this->topologyExpires = 0;
                }
                if ($node !== $seed) {
                    $connection->close();
                    $connection = $target;
                }
            }
            for ($attempt = 0; ; $attempt++) {
                try {
                    if ($asking)
                        invariant(
                            await $connection->request(
                                vec['ASKING'],
                                $this->timeout,
                            ) ===
                                'OK',
                            'Redis Cluster rejected ASKING',
                        );
                    return await $connection->request($args, $this->timeout);
                } catch (\Hacklar\RedisCommandError $error) {
                    $reply = Str\split($error->reply, ' ', 3);
                    $kind = $reply[0];
                    if (
                        ($kind !== 'MOVED' && $kind !== 'ASK') ||
                        C\count($reply) !== 3 ||
                        $attempt >= 4
                    )
                        throw $error;
                    $address = $reply[2];
                    $separator = Str\search_last($address, ':');
                    invariant(
                        $separator is nonnull,
                        'Invalid Redis Cluster redirect address',
                    );
                    $host = Str\trim(Str\slice($address, 0, $separator), '[]');
                    $port = self::port(Str\slice($address, $separator + 1));
                    $node = tuple($host === '' ? $node[0] : $host, $port);
                    $asking = $kind === 'ASK';
                    if (!$asking)
                        $this->redirects[self::slotNumber($reply[1])] = $node;
                    $connection->close();
                    $connection = await ($this->connect)($node);
                }
            }
        } finally {
            $connection->close();
        }
    }

    public async function dedicated(
        string $key,
    ): Awaitable<\Illuminate\Redis\Connections\Connection> {
        list($seed, $connection) = await $this->open();
        try {
            $node = await $this->owner($seed, $connection, self::slot($key));
            if ($node === $seed) return $connection;
        } catch (\Throwable $error) {
            $connection->close();
            throw $error;
        }
        $connection->close();
        return await ($this->connect)($node);
    }

    public async function pipeline(
        vec<vec<string>> $commands,
        bool $transaction,
    ): Awaitable<vec<\Hacklar\RedisReply>> {
        list($seed, $connection) = await $this->open();
        try {
            $slots = vec[];
            $transactionSlot = null;
            foreach ($commands as $command) {
                $slot = await $this->commandSlot($connection, $command);
                if ($transaction && $slot is nonnull) {
                    invariant(
                        $transactionSlot is null || $slot === $transactionSlot,
                        'Redis Cluster commands must use one hash slot',
                    );
                    $transactionSlot = $slot;
                }
                $slots[] = $slot;
            }
            if ($transaction) {
                $node = $seed;
                if ($transactionSlot is nonnull)
                    $node = await $this->owner(
                        $seed,
                        $connection,
                        $transactionSlot,
                    );
                return await $this->pipelineAt(
                    $commands,
                    true,
                    $seed,
                    $node,
                    $connection,
                );
            }

            // Batch consecutive commands on the same primary while preserving
            // the original execution and reply order across primaries.
            $results = vec[];
            $last = $seed;
            $batch = vec[];
            foreach ($commands as $index => $command) {
                $slot = $slots[$index];
                $node = $seed;
                if ($slot is nonnull)
                    $node = await $this->owner($seed, $connection, $slot);
                if ($last !== $node && !C\is_empty($batch)) {
                    $results = Vec\concat(
                        $results,
                        await $this->pipelineAt(
                            $batch,
                            false,
                            $seed,
                            $last,
                            $connection,
                        ),
                    );
                    $batch = vec[];
                }
                $batch[] = $command;
                $last = $node;
            }
            if (C\is_empty($batch)) return $results;
            return Vec\concat(
                $results,
                await $this->pipelineAt(
                    $batch,
                    false,
                    $seed,
                    $last,
                    $connection,
                ),
            );
        } finally {
            $connection->close();
        }
    }

    private async function pipelineAt(
        vec<vec<string>> $commands,
        bool $transaction,
        \Hacklar\RedisNode $seed,
        \Hacklar\RedisNode $node,
        \Illuminate\Redis\Connections\Connection $origin,
    ): Awaitable<vec<\Hacklar\RedisReply>> {
        if ($node === $seed)
            return await $origin->pipeline(
                $commands,
                $transaction,
                $this->timeout,
            );
        $connection = await ($this->connect)($node);
        try {
            return await $connection->pipeline(
                $commands,
                $transaction,
                $this->timeout,
            );
        } finally {
            $connection->close();
        }
    }

    private async function commandSlot(
        \Illuminate\Redis\Connections\Connection $connection,
        vec<string> $command,
    ): Awaitable<?int> {
        invariant(!C\is_empty($command), 'Empty Redis command');
        if (
            ($command[2] ?? null) === '0' &&
            C\contains(
                keyset[
                    'EVAL',
                    'EVALSHA',
                    'EVAL_RO',
                    'EVALSHA_RO',
                    'FCALL',
                    'FCALL_RO',
                ],
                Str\uppercase($command[0]),
            )
        )
            return null;
        try {
            $keys = await $connection->request(
                Vec\concat(vec['COMMAND', 'GETKEYS'], $command),
                $this->timeout,
            );
        } catch (\Hacklar\RedisCommandError $error) {
            if ($error->reply === 'ERR The command has no key arguments')
                return null;
            throw $error;
        }
        invariant($keys is vec<_>, 'Invalid Redis Cluster command keys');
        $slot = null;
        foreach ($keys as $key) {
            $candidate = self::slot($key as string);
            invariant(
                $slot is null || $slot === $candidate,
                'Redis Cluster commands must use one hash slot',
            );
            $slot = $candidate;
        }
        return $slot;
    }

    private async function owner(
        \Hacklar\RedisNode $seed,
        \Illuminate\Redis\Connections\Connection $connection,
        int $slot,
    ): Awaitable<\Hacklar\RedisNode> {
        $now = \clock_gettime_ns(\CLOCK_MONOTONIC);
        if ($now >= $this->topologyExpires) {
            // Preserve newer MOVED hints received while this request is suspended.
            $this->redirects = dict[];
            $slots = await $connection->request(
                vec['CLUSTER', 'SLOTS'],
                $this->timeout,
            );
            invariant($slots is vec<_>, 'Invalid Redis Cluster topology');
            $ranges = vec[];
            foreach ($slots as $entry) {
                invariant(
                    $entry is vec<_> && C\count($entry) >= 3,
                    'Invalid Redis Cluster slot range',
                );
                $node = $entry[2];
                invariant(
                    $node is vec<_> && C\count($node) >= 2,
                    'Invalid Redis Cluster primary node',
                );
                $host = $node[0];
                invariant(
                    $host is string || $host is null,
                    'Invalid Redis Cluster hostname',
                );
                $first = self::slotNumber($entry[0] as int);
                $last = self::slotNumber($entry[1] as int);
                invariant($last >= $first, 'Invalid Redis Cluster slot bounds');
                $ranges[] = shape(
                    'first' => $first,
                    'last' => $last,
                    'node' => tuple(
                        $host is null || $host === '' ? $seed[0] : $host,
                        self::port($node[1] as int),
                    ),
                );
            }
            $this->ranges = $ranges;
            $this->topologyExpires = $now + 30000000000;
        }
        $redirect = $this->redirects[$slot] ?? null;
        if ($redirect is nonnull) return $redirect;
        foreach ($this->ranges as $range) {
            if ($slot >= $range['first'] && $slot <= $range['last'])
                return $range['node'];
        }
        return $seed;
    }

    private static function slot(string $key): int {
        $start = Str\search($key, '{');
        if ($start is nonnull) {
            $end = Str\search($key, '}', $start + 1);
            if ($end is nonnull && $end > $start + 1)
                $key = Str\slice($key, $start + 1, $end - $start - 1);
        }
        $crc = 0; // Redis Cluster uses CRC-16/XMODEM.
        for ($i = 0; $i < Str\length($key); $i++) {
            $crc ^= \ord($key[$i]) << 8;
            for ($bit = 0; $bit < 8; $bit++) {
                $crc = ($crc << 1) ^ (($crc & 0x8000) === 0 ? 0 : 0x1021);
                $crc &= 0xffff;
            }
        }
        return $crc % 16384;
    }

    private static function slotNumber(arraykey $value): int {
        $number = \Hacklar\Value::integer($value);
        invariant(
            $number >= 0 && $number < 16384,
            'Invalid Redis Cluster slot',
        );
        return $number;
    }

    private static function port(arraykey $value): int {
        $number = \Hacklar\Value::integer($value);
        invariant(
            $number > 0 && $number <= 65535,
            'Invalid Redis Cluster port',
        );
        return $number;
    }
}
