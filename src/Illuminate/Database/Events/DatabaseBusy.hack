namespace Illuminate\Database\Events;

// db:monitor found more open connections than its --max.
final class DatabaseBusy {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $connectionName,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public int $connections,
    ) {}
}
