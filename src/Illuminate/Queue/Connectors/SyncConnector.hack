namespace Illuminate\Queue\Connectors;

/**
 * Opens a sync connection: QueueManager runs a connection added with this
 * connector in Hacklar\JobQueue's sync mode, which runs each job when it
 * is pushed (after the transaction commits, when pushed inside one).
 */
final class SyncConnector implements ConnectorInterface {
    // Establish a queue connection.
    public function connect(
        \Illuminate\Database\Connection $_db,
        string $_queue,
        bool $_shortPoll,
    ): ?\Illuminate\Queue\Queue {
        return null;
    }
}
