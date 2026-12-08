namespace Illuminate\Queue\Connectors;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\QueueFailedOver;

/**
 * Opens a FailoverQueue over the named connections of the queue manager,
 * each opened for the same queue name. Laravel reads the connection names
 * from the config array; here the connector takes them.
 */
/* HAKANA_IGNORE[UnusedClass] Laravel API. */
final class FailoverConnector implements ConnectorInterface {
    public function __construct(
        protected \Illuminate\Queue\QueueManager $manager,
        protected vec<string> $connections,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        protected ?Dispatcher<QueueFailedOver> $events = null,
    ) {}

    // Establish a queue connection.
    public function connect(
        \Illuminate\Database\Connection $db,
        string $queue,
        bool $shortPoll,
    ): \Illuminate\Queue\FailoverQueue {
        $queues = vec[];
        foreach ($this->connections as $name) {
            $driver =
                $this->manager->connection($db, $name, $queue, $shortPoll);
            invariant(
                $driver is nonnull,
                'Failover connection %s has no driver queue',
                $name,
            );
            $queues[] = tuple($name, $driver);
        }
        return new \Illuminate\Queue\FailoverQueue($queues, $this->events);
    }
}
