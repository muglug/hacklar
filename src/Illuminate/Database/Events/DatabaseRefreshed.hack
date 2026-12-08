namespace Illuminate\Database\Events;

// migrate:fresh dropped and re-ran every migration.
final class DatabaseRefreshed
    implements \Illuminate\Contracts\Database\Events\MigrationEvent {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?string $database = null,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public bool $seeding = false,
    ) {}
}
