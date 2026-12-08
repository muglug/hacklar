namespace Illuminate\Database\Events;

/**
 * Laravel's base for one migration's events. Migrations here are manifest
 * records rather than Migration objects, so $migration is the record; $name
 * is its ID and $method 'up' or 'down'.
 */
abstract class MigrationEvent
    implements \Illuminate\Contracts\Database\Events\MigrationEvent {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \HackCompat\Migration $migration,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $method,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?string $name = null,
    ) {}
}
