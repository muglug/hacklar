namespace Illuminate\Database\Events;

// schema:dump --prune removed the migration files at the path.
final class MigrationsPruned {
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
