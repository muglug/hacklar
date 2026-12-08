namespace Illuminate\Database\Events;

// Laravel's base for connection events: the connection and its name.
abstract class ConnectionEvent {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
    public string $connectionName;

    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \Illuminate\Database\Connection $connection,
    ) {
        $this->connectionName = $connection->getName();
    }
}
