namespace Illuminate\Queue;

use namespace HH\Lib\{C, Regex};
final class QueueManager {
    private dict<string, (?\Hacklar\QueueTransportFactory, ?string)>
        $connections = dict[
            'database' => tuple(null, null),
            'sync' => tuple(null, null),
            'discard' => tuple(null, null),
        ];
    public function __construct(
        private string $defaultConnection = 'database',
        private string $defaultQueue = 'default',
    ) {}

    public function add(
        string $name,
        \Hacklar\QueueTransportFactory $connect,
        ?string $defaultQueue = null,
    ): void {
        self::validateName($name);
        invariant(
            !C\contains_key($this->connections, $name),
            'Duplicate queue connection',
        );
        if ($defaultQueue is nonnull) self::validateQueueName($defaultQueue);
        $this->connections[$name] = tuple($connect, $defaultQueue);
    }

    public function getDefaultDriver(): string {
        return $this->defaultConnection;
    }

    public function setDefaultDriver(string $name): void {
        $this->defaultConnection = $name;
    }

    public static function validateName(string $name): void {
        invariant(
            Regex\matches($name, re'/^[A-Za-z0-9_-]{1,80}$/D'),
            'Invalid queue connection name',
        );
    }

    public static function validateQueueName(string $name): void {
        invariant(
            Regex\matches($name, re'/^[a-zA-Z0-9_-]{1,95}(?:\.fifo)?$/D'),
            'Invalid queue name',
        );
    }

    public function select(
        ?string $connection = null,
        ?string $queue = null,
    ): (string, string) {
        $name = $connection ?? $this->getDefaultDriver();
        $definition = $this->connections[$name] ?? null;
        invariant($definition is nonnull, 'Unknown queue connection %s', $name);
        $lane = $queue ?? $definition[1] ?? $this->defaultQueue;
        self::validateQueueName($lane);
        return tuple($name, $lane);
    }

    public function connection(
        \Illuminate\Database\Connection $db,
        ?string $connection = null,
        ?string $queue = null,
        bool $shortPoll = false,
    ): ?\Hacklar\QueueTransport {
        list($name, $lane) = $this->select($connection, $queue);
        $factory = $this->connections[$name][0];
        $transport = $factory is null ? null : $factory($db, $lane, $shortPoll);
        return $transport is \Illuminate\Queue\RedisQueue
            ? $transport->onConnection($name)
            : $transport;
    }
}
