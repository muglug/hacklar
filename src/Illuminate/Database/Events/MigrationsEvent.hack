namespace Illuminate\Database\Events;

/**
 * Laravel's base for a migration run's events. $method is 'up' or 'down';
 * $options are the run's options, such as pretend and step.
 */
abstract class MigrationsEvent
    implements \Illuminate\Contracts\Database\Events\MigrationEvent {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $method,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public dict<string, mixed> $options = dict[],
    ) {}
}
