namespace Illuminate\Queue\Connectors;

/**
 * Opens a NullQueue. QueueManager runs a connection added with this
 * connector in Hacklar\JobQueue's discard mode, which drops each job.
 */
final class NullConnector implements ConnectorInterface {
    // Establish a queue connection.
    public function connect(
        \Illuminate\Database\Connection $_db,
        string $queue,
        bool $_shortPoll,
    ): \Illuminate\Queue\NullQueue {
        return new \Illuminate\Queue\NullQueue($queue);
    }
}
