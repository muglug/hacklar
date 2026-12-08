namespace Illuminate\Database\Events;

// A migration whose shouldRun check declined it.
final class MigrationSkipped
    implements \Illuminate\Contracts\Database\Events\MigrationEvent {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $migrationName,
    ) {}
}
