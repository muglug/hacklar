namespace Illuminate\Redis\Events;

use type Illuminate\Redis\Connections\Connection;

// Laravel's Illuminate\Redis\Events\CommandFailed.
final class CommandFailed {
    // The name of the Redis connection.
    public ?string $connectionName;

    // Create a new event instance.
    public function __construct(
        public string $command,
        public vec<string> $parameters,
        public \Throwable $exception,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public Connection $connection,
    ) {
        $this->connectionName = $connection->getName();
    }
}
