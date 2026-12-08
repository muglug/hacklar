namespace Illuminate\Database\Events;

final class NoPendingMigrations
    implements \Illuminate\Contracts\Database\Events\MigrationEvent {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $method,
    ) {}
}
