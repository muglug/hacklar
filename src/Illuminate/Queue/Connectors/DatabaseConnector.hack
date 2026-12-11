namespace Illuminate\Queue\Connectors;

/**
 * Opens the built-in database queue (the lara_jobs table), which
 * Hacklar\JobQueue runs over the database connection itself, so there is
 * no driver queue object.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class DatabaseConnector implements ConnectorInterface {
    // Create a new connector instance. connect() is given the connection
    // the queue runs over, so the resolver is kept for Laravel's shape.
    public function __construct(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel API. */
        protected ?\Illuminate\Database\ConnectionResolverInterface $connections =
            null,
    ) {}

    // Establish a queue connection.
    public function connect(
        \Illuminate\Database\Connection $_db,
        string $_queue,
        bool $_shortPoll,
    ): ?\Illuminate\Queue\Queue {
        return null;
    }
}
