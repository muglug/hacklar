namespace Hacklar;

use namespace HH\Lib\OS;
type RedisMessage =
    shape('channel' => string, 'pattern' => ?string, 'payload' => string);

final class RedisSubscription {
    private bool $closed = false;
    private bool $reading = false;

    public function __construct(
        private \Illuminate\Redis\Connections\Connection $connection,
        private (function(): Awaitable<
            \Illuminate\Redis\Connections\Connection,
        >) $connect,
    ) {}

    public function close(): void {
        $this->closed = true;
        $this->connection->close();
    }

    public async function next(): Awaitable<?\Hacklar\RedisMessage> {
        invariant(
            !$this->reading,
            'Redis subscription already has a pending read',
        );
        if ($this->isClosed()) return null;
        $this->reading = true;
        try {
            while (!$this->isClosed()) {
                try {
                    return await $this->connection->readMessage();
                } catch (OS\ErrnoException $_) {
                    if ($this->isClosed()) return null;
                    $this->connection->close();
                    if (!await $this->reconnect()) return null;
                }
            }
            return null;
        } finally {
            $this->reading = false;
        }
    }

    private function isClosed(): bool {
        return $this->closed;
    }

    private async function reconnect(): Awaitable<bool> {
        // TCP connection failures may outlast a restart. A successful reconnect
        // re-establishes all subscriptions before reading the next frame.
        $until = \clock_gettime_ns(\CLOCK_MONOTONIC) + 30000000000;
        while (!$this->isClosed()) {
            try {
                $connection = await ($this->connect)();
                if ($this->isClosed()) {
                    $connection->close();
                    return false;
                }
                $this->connection = $connection;
                return true;
            } catch (OS\ErrnoException $failure) {
                if (\clock_gettime_ns(\CLOCK_MONOTONIC) >= $until)
                    throw $failure;
                await \HH\Asio\usleep(100000);
            }
        }
        return false;
    }
}
