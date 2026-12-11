namespace HackCompat\Redis;

use namespace HH\Lib\{C, IO, Str};
// One socket speaking RESP to a Redis server: requests, pipelines and
// subscriptions. Illuminate\Redis\Connections\Connection opens these.
final class RespConnection {
    private IO\BufferedReader $reader;
    private bool $closed = false;
    private bool $reading = false;

    public function __construct(private IO\CloseableReadWriteHandle $socket) {
        $this->reader = new IO\BufferedReader($socket);
    }

    public function isClosed(): bool {
        return $this->closed;
    }

    // Whether an idle socket is still open: a non-blocking read finds no
    // data. EOF (the server closed it, as CLIENT KILL or a timeout does),
    // stray bytes or an error close it, so it is never written to.
    public function isIdleOpen(): bool {
        if ($this->closed) return false;
        try {
            $this->reader->readImpl(1);
        } catch (\HH\Lib\OS\BlockingIOException $_) {
            return true;
        } catch (\Throwable $_) {
        }
        $this->close();
        return false;
    }

    public function close(): void {
        if (!$this->closed) {
            $this->closed = true;
            $this->socket->close();
        }
    }

    public async function request(
        vec<string> $args,
        ?int $timeout = null,
    ): Awaitable<\Hacklar\RedisReply> {
        $this->begin();
        try {
            await $this->write(self::encode($args));
            return await self::reply($this->reader, 0, $timeout);
        } catch (\Hacklar\RedisCommandError $error) {
            // A top-level error has no remaining bytes. An embedded error can
            // leave further elements unread, so this socket cannot be reused.
            if ($error->nested) $this->close();
            throw $error;
        } catch (\Throwable $error) {
            $this->close();
            throw $error;
        } finally {
            $this->reading = false;
        }
    }

    public async function pipeline(
        vec<vec<string>> $commands,
        bool $transaction,
        ?int $timeout,
    ): Awaitable<vec<\Hacklar\RedisReply>> {
        $this->begin();
        try {
            $frames = vec[];
            if ($transaction) $frames[] = self::encode(vec['MULTI']);
            foreach ($commands as $args)
                $frames[] = self::encode($args);
            if ($transaction) $frames[] = self::encode(vec['EXEC']);
            if (C\is_empty($frames)) return vec[];
            await $this->write(Str\join($frames, ''));
            if ($transaction)
                invariant(
                    await self::reply($this->reader, 0, $timeout) === 'OK',
                    'Cannot start Redis transaction',
                );
            $results = vec[];
            foreach ($commands as $_) {
                $result = await self::reply($this->reader, 0, $timeout);
                if ($transaction)
                    invariant(
                        $result === 'QUEUED',
                        'Redis command was not queued',
                    );
                else $results[] = $result;
            }
            if (!$transaction) return $results;
            $all = await self::reply($this->reader, 0, $timeout);
            invariant($all is vec<_>, 'Redis transaction aborted');
            foreach ($all as $item) {
                invariant(
                    $item is null ||
                        $item is string ||
                        $item is int ||
                        $item is vec<_>,
                    'Invalid MULTI reply',
                );
                $results[] = $item;
            }
            return $results;
        } catch (\Throwable $error) {
            $this->close();
            throw $error;
        } finally {
            $this->reading = false;
        }
    }

    public async function openSubscription(
        vec<string> $names,
        bool $patterns,
        int $timeout,
    ): Awaitable<void> {
        $this->begin();
        try {
            $command = $patterns ? 'psubscribe' : 'subscribe';
            await $this->write(
                self::encode(
                    \HH\Lib\Vec\concat(vec[Str\uppercase($command)], $names),
                ),
            );
            foreach ($names as $index => $name) {
                $reply = await self::reply($this->reader, 0, $timeout);
                invariant(
                    $reply === vec[$command, $name, $index + 1],
                    'Unexpected Redis subscribe acknowledgement',
                );
            }
        } finally {
            $this->reading = false;
        }
    }

    public async function readMessage(): Awaitable<\Hacklar\RedisMessage> {
        $this->begin();
        try {
            $reply = await self::reply($this->reader, 0, null);
            invariant($reply is vec<_>, 'Invalid Redis message');
            if (C\count($reply) === 3 && $reply[0] === 'message')
                return shape(
                    'channel' => $reply[1] as string,
                    'pattern' => null,
                    'payload' => $reply[2] as string,
                );
            invariant(
                C\count($reply) === 4 && $reply[0] === 'pmessage',
                'Invalid Redis message type',
            );
            return shape(
                'channel' => $reply[2] as string,
                'pattern' => $reply[1] as string,
                'payload' => $reply[3] as string,
            );
        } finally {
            $this->reading = false;
        }
    }

    private function begin(): void {
        invariant(!$this->closed, 'Redis connection is closed');
        invariant(
            !$this->reading,
            'Redis connection already has a pending operation',
        );
        $this->reading = true;
    }

    private function write(string $data): Awaitable<void> {
        return $this->socket->writeAllAsync(
            $data,
            \Illuminate\Redis\Connections\Connection::TIMEOUT_NS,
        );
    }

    private static function encode(vec<string> $args): string {
        invariant(!C\is_empty($args), 'Empty Redis command');
        $parts = vec['*'.(string)C\count($args)];
        foreach ($args as $arg) {
            $parts[] = '$'.(string)Str\length($arg);
            $parts[] = $arg;
        }
        return Str\join($parts, "\r\n")."\r\n";
    }
    private static async function reply(
        IO\BufferedReader $reader,
        int $depth,
        ?int $timeout,
    ): Awaitable<\Hacklar\RedisReply> {
        invariant($depth <= 64, 'Redis reply exceeds nesting limit');
        $type = await $reader->readByteAsync($timeout);
        $line = '';
        while (Str\length($line) <= 4096) {
            $byte = await $reader->readByteAsync($timeout);
            if ($byte === "\r") break;
            $line .= $byte;
        }
        $end = await $reader->readByteAsync($timeout);
        invariant(
            Str\length($line) <= 4096 && $end === "\n",
            'Invalid Redis reply',
        );
        if ($type === '+') return $line;
        if ($type === '-')
            throw new \Hacklar\RedisCommandError($line, $depth > 0);
        $size = (int)$line;
        invariant((string)$size === $line, 'Invalid Redis integer');
        if ($type === ':') return $size;
        if ($type === '*') {
            invariant(
                $size >= -1 && $size <= 1048576,
                'Invalid Redis array length',
            );
            if ($size === -1) return null;
            $items = vec[];
            for ($i = 0; $i < $size; $i++)
                $items[] = await self::reply($reader, $depth + 1, $timeout);
            return $items;
        }
        invariant(
            $type === '$' && $size >= -1 && $size <= 536870912,
            'Expected scalar Redis reply',
        );
        if ($size === -1) return null;
        $body = await $reader->readFixedSizeAsync($size + 2, $timeout);
        invariant(Str\ends_with($body, "\r\n"), 'Invalid Redis bulk reply');
        return Str\slice($body, 0, $size);
    }
}
