namespace Illuminate\Queue;

use namespace HH\Lib\{C, Regex};
final class QueueManager {
  private dict<string, (?\Lara\QueueTransportFactory, ?string)> $connections =
    dict[
      'database' => tuple(null, null),
      'sync' => tuple(null, null),
      'discard' => tuple(null, null),
    ];
  private dict<string, \Lara\WorkflowDriver> $workflowDrivers = dict[];

  public function __construct(
    private string $defaultConnection = 'database',
    private string $defaultQueue = 'default',
  ) {}

  public function add(
    string $name,
    \Lara\QueueTransportFactory $connect,
    ?string $defaultQueue = null,
  ): void {
    self::validateName($name);
    invariant(
      !C\contains_key($this->connections, $name),
      'Duplicate queue connection',
    );
    if ($defaultQueue is nonnull) \Lara\JobQueue::validateQueue($defaultQueue);
    $this->connections[$name] = tuple($connect, $defaultQueue);
  }

  public function addWorkflowDriver(
    string $name,
    \Lara\WorkflowDriver $driver,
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

  public function workflowDriver(string $name): \Lara\WorkflowDriver {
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
    \Lara\JobQueue::validateQueue($lane);
    return tuple($name, $lane);
  }

  public function open(
    \Illuminate\Database\Connection $db,
    ?string $connection = null,
    ?string $queue = null,
    ?\Illuminate\Log\Logger $logger = null,
    bool $shortPoll = false,
  ): \Lara\JobQueue {
    list($name, $lane) = $this->select($connection, $queue);
    $factory = $this->connections[$name][0];
    $transport = $factory is null ? null : $factory($db, $lane, $shortPoll);
    if ($transport is \Illuminate\Queue\RedisQueue)
      $transport = $transport->onConnection($name);
    return new \Lara\JobQueue(
      $db,
      $transport,
      $logger,
      \Lara\ImmediateQueue::coerce($name),
      $lane,
      $name,
      $this,
      $shortPoll,
    );
  }
}
