namespace Lara;

use namespace HH\Lib\{C, Regex};

type QueueTransportFactory = (function(
  Database,
  string,
  bool,
): ?QueueTransport);

final class QueueConnections {
  private dict<string, (?QueueTransportFactory, ?string)> $connections = dict[
    'database' => tuple(null, null),
    'sync' => tuple(null, null),
    'discard' => tuple(null, null),
  ];
  private dict<string, WorkflowDriver> $workflowDrivers = dict[];

  public function __construct(
    private string $defaultConnection = 'database',
    private string $defaultQueue = 'default',
  ) {}

  public function add(
    string $name,
    QueueTransportFactory $connect,
    ?string $defaultQueue = null,
  ): void {
    self::validateName($name);
    invariant(
      !C\contains_key($this->connections, $name),
      'Duplicate queue connection',
    );
    if ($defaultQueue is nonnull) JobQueue::validateQueue($defaultQueue);
    $this->connections[$name] = tuple($connect, $defaultQueue);
  }

  public function addWorkflowDriver(
    string $name,
    WorkflowDriver $driver,
  ): void {
    self::validateName($name);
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

  public function workflowDriver(string $name): WorkflowDriver {
    $driver = $this->workflowDrivers[$name] ?? null;
    invariant($driver is nonnull, 'Unknown workflow store %s', $name);
    return $driver;
  }

  public static function validateName(string $name): void {
    invariant(
      Regex\matches($name, re'/^[A-Za-z0-9_-]{1,80}$/D'),
      'Invalid queue connection name',
    );
  }

  public function select(
    ?string $connection = null,
    ?string $queue = null,
  ): (string, string) {
    $name = $connection ?? $this->defaultConnection;
    $definition = $this->connections[$name] ?? null;
    invariant($definition is nonnull, 'Unknown queue connection %s', $name);
    $lane = $queue ?? $definition[1] ?? $this->defaultQueue;
    JobQueue::validateQueue($lane);
    return tuple($name, $lane);
  }

  public function open(
    Database $db,
    ?string $connection = null,
    ?string $queue = null,
    ?Logger $logger = null,
    bool $shortPoll = false,
  ): JobQueue {
    list($name, $lane) = $this->select($connection, $queue);
    $factory = $this->connections[$name][0];
    $transport = $factory is null ? null : $factory($db, $lane, $shortPoll);
    if ($transport is RedisQueue) $transport = $transport->onConnection($name);
    return new JobQueue(
      $db,
      $transport,
      $logger,
      ImmediateQueue::coerce($name),
      $lane,
      $name,
      $this,
      $shortPoll,
    );
  }
}
