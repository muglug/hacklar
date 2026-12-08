namespace Hacklar;

use namespace HH\Lib\C;
use type Illuminate\Queue\QueueManager;

type QueueTransportFactory = (function(
    \Illuminate\Database\Connection,
    string,
    bool,
): ?\Illuminate\Queue\Queue);

final class QueueConnections {
    private QueueManager $manager;
    private dict<string, \Laravel\Workflow\WorkflowDriver> $workflowDrivers =
        dict[];

    public function __construct(
        string $defaultConnection = 'database',
        string $defaultQueue = 'default',
    ) {
        $this->manager = new QueueManager($defaultConnection, $defaultQueue);
    }

    public function manager(): QueueManager {
        return $this->manager;
    }

    public function add(
        string $name,
        QueueTransportFactory $connect,
        ?string $defaultQueue = null,
    ): void {
        $this->manager->add($name, $connect, $defaultQueue);
    }

    public function select(
        ?string $connection = null,
        ?string $queue = null,
    ): (string, string) {
        return $this->manager->select($connection, $queue);
    }

    public function open(
        \Illuminate\Database\Connection $db,
        ?string $connection = null,
        ?string $queue = null,
        ?\Illuminate\Log\Logger $logger = null,
        bool $shortPoll = false,
    ): JobQueue {
        list($name, $lane) = $this->select($connection, $queue);
        return new JobQueue(
            $db,
            $this->manager->connection($db, $name, $lane, $shortPoll),
            $logger,
            $this->manager->immediateMode($name),
            $lane,
            $name,
            $this,
            $shortPoll,
        );
    }

    public function addWorkflowDriver(
        string $name,
        \Laravel\Workflow\WorkflowDriver $driver,
    ): void {
        QueueManager::validateName($name);
        invariant(
            $name !== 'database' && $name !== 'sql',
            'Reserved workflow store name %s',
            $name,
        );
        invariant(
            !C\contains_key($this->workflowDrivers, $name),
            'Duplicate workflow driver %s',
            $name,
        );
        $this->workflowDrivers[$name] = $driver;
    }

    public function workflowDriver(
        string $name,
    ): \Laravel\Workflow\WorkflowDriver {
        $driver = $this->workflowDrivers[$name] ?? null;
        invariant($driver is nonnull, 'Unknown workflow store %s', $name);
        return $driver;
    }
}
