namespace Illuminate\Queue\Connectors;

/**
 * Opens the built-in database queue (the lara_jobs table), which
 * Hacklar\JobQueue runs over the database connection itself, so there is
 * no driver queue object.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class DatabaseConnector implements ConnectorInterface {
    // Establish a queue connection.
    public function connect(
        \Illuminate\Database\Connection $_db,
        string $_queue,
        bool $_shortPoll,
    ): ?\Illuminate\Queue\Queue {
        return null;
    }
}
