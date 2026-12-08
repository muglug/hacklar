namespace Illuminate\Queue\Connectors;

/**
 * Opens a queue connection for one queue name. Laravel passes a config
 * array; here a connector holds its own configuration and is given the
 * database connection (whose transactions the queue's outbox joins), the
 * queue name and whether the worker polls several queues. It returns the
 * driver queue, or null for the built-in database queue, which
 * Hacklar\JobQueue runs itself.
 */
interface ConnectorInterface {
    // Establish a queue connection.
    public function connect(
        \Illuminate\Database\Connection $db,
        string $queue,
        bool $shortPoll,
    ): ?\Illuminate\Queue\Queue;
}
