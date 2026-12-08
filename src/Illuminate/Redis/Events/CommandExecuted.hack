namespace Illuminate\Redis\Events;

use type Illuminate\Redis\Connections\Connection;

// Laravel's Illuminate\Redis\Events\CommandExecuted. The parameters are
// the command's string arguments, as sent.
final class CommandExecuted {
    // The name of the Redis connection.
    public ?string $connectionName;

    // Create a new event instance.
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $command,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public vec<string> $parameters,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public ?float $time,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public Connection $connection,
    ) {
        $this->connectionName = $connection->getName();
    }
}
