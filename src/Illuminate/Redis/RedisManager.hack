namespace Illuminate\Redis;
final class RedisManager {
    private dict<string, \Hacklar\Redis> $connections;

    public function __construct(\Hacklar\Redis $default) {
        $this->connections = dict['default' => $default];
    }

    public function add(string $name, \Hacklar\Redis $connection): void {
        invariant($name !== '', 'Redis connection name must not be empty');
        $this->connections[$name] = $connection;
    }

    public function remove(string $name): void {
        invariant(
            $name !== 'default',
            'Cannot remove the default Redis connection',
        );
        unset($this->connections[$name]);
    }

    public function connection(string $name = 'default'): \Hacklar\Redis {
        $connection = $this->connections[$name] ?? null;
        invariant($connection is nonnull, 'Unknown Redis connection %s', $name);
        return $connection;
    }
}
