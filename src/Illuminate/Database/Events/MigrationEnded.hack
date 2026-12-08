namespace Illuminate\Database\Events;

final class MigrationEnded extends MigrationEvent {
    // The duration is in milliseconds.
    public function __construct(
        \HackCompat\Migration $migration,
        string $method,
        ?string $name = null,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?float $duration = null,
    ) {
        parent::__construct($migration, $method, $name);
    }
}
