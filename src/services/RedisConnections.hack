namespace Lara;

final class RedisConnections {
  private dict<string, Redis> $connections;

  public function __construct(Redis $default) {
    $this->connections = dict['default' => $default];
  }

  public function add(string $name, Redis $connection): void {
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

  public function get(string $name = 'default'): Redis {
    $connection = $this->connections[$name] ?? null;
    invariant($connection is nonnull, 'Unknown Redis connection %s', $name);
    return $connection;
  }
}
