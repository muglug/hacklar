namespace Illuminate\Database\Events;

// A migration run loaded the schema file at the path.
final class SchemaLoaded {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
    public string $connectionName;

    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \Illuminate\Database\Connection $connection,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $path,
    ) {
        $this->connectionName = $connection->getName();
    }
}
