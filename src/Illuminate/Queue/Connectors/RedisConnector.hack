namespace Illuminate\Queue\Connectors;

/**
 * Opens a RedisQueue on a Redis client. Laravel resolves the client from
 * the Redis manager by connection name; here the connector takes the
 * client, and the queue connection name partitions its outbox.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class RedisConnector implements ConnectorInterface {
    public function __construct(
        protected \Illuminate\Redis\Connections\Connection $redis,
        protected string $connection = 'redis',
    ) {}

    // Establish a queue connection.
    public function connect(
        \Illuminate\Database\Connection $_db,
        string $queue,
        bool $_shortPoll,
    ): \Illuminate\Queue\RedisQueue {
        return new \Illuminate\Queue\RedisQueue(
            $this->redis,
            $queue,
            $this->connection,
        );
    }
}
