namespace Illuminate\Database\Events;

final class MigrationFailed extends MigrationEvent {
    public function __construct(
        \HackCompat\Migration $migration,
        string $method,
        ?string $name,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public \Throwable $exception,
    ) {
        parent::__construct($migration, $method, $name);
    }
}
