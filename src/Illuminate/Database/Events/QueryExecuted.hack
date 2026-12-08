namespace Illuminate\Database\Events;

/**
 * Laravel's QueryExecuted. The SQL is the statement text with ? placeholders
 * and the bindings its values; time is in milliseconds. toRawSql() writes the
 * bindings into the SQL as the connection's raw query log does.
 */
final class QueryExecuted {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
    public string $connectionName;

    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $sql,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public vec<\HackCompat\Scalar> $bindings,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?float $time,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \Illuminate\Database\Connection $connection,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        public ?string $readWriteType = null,
    ) {
        $this->connectionName = $connection->getName();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function toRawSql(): string {
        return $this->connection
            ->substituteBindingsIntoRawSql($this->sql, $this->bindings);
    }
}
