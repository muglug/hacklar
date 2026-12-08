namespace Illuminate\Database\Events;

/**
 * Laravel fires this once PDO prepares a statement. Statements here are
 * checked \Hacklar\Sql values, which the drivers prepare themselves, so the
 * connection fires it with the statement just before running it.
 */
final class StatementPrepared {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \Illuminate\Database\Connection $connection,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \Hacklar\Sql $statement,
    ) {}
}
