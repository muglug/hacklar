namespace Lara;

final class WorkflowRunInfo {
  public function __construct(
    public string $id,
    public string $name,
    public int $generation,
    public WorkContext $context,
  ) {}
}

final class WorkflowCompleted {
  public function __construct(
    public WorkflowRunInfo $run,
    public ?string $output,
  ) {}
}

final class WorkflowFailed {
  public function __construct(
    public WorkflowRunInfo $run,
    public \Throwable $error,
  ) {}
}

final class WorkflowCancelledEvent {
  public function __construct(
    public WorkflowRunInfo $run,
    public ?string $reason,
  ) {}
}

final class WorkflowEvents {
  private Events<WorkflowCompleted> $completed;
  private Events<WorkflowFailed> $failed;
  private Events<WorkflowCancelledEvent> $cancelled;

  public function __construct(private ?Logger $logger = null) {
    $this->completed = new Events<WorkflowCompleted>();
    $this->failed = new Events<WorkflowFailed>();
    $this->cancelled = new Events<WorkflowCancelledEvent>();
  }

  public function completed(): Events<WorkflowCompleted> {
    return $this->completed;
  }

  public function failed(): Events<WorkflowFailed> {
    return $this->failed;
  }

  public function cancelled(): Events<WorkflowCancelledEvent> {
    return $this->cancelled;
  }

  public async function publishCompleted(
    WorkflowRunInfo $run,
    ?string $output = null,
  ): Awaitable<void> {
    await $this->completed->dispatchSafely(
      new WorkflowCompleted($run, $output),
      $this->reporter($run, 'completed'),
    );
  }

  public async function publishFailed(
    WorkflowRunInfo $run,
    \Throwable $error,
  ): Awaitable<void> {
    await $this->failed->dispatchSafely(
      new WorkflowFailed($run, $error),
      $this->reporter($run, 'failed'),
    );
  }

  public async function publishCancelled(
    WorkflowRunInfo $run,
    ?string $reason = null,
  ): Awaitable<void> {
    await $this->cancelled->dispatchSafely(
      new WorkflowCancelledEvent($run, $reason),
      $this->reporter($run, 'cancelled'),
    );
  }

  private function reporter(WorkflowRunInfo $run, string $kind): (function(
    \Throwable,
  ): void) {
    return $failure ==> {
      $log = $this->logger?->forContext($run->context);
      $log?->log(
        LogLevel::ERROR,
        'Workflow listener failed',
        dict[
          'run_id' => $run->id,
          'workflow' => $run->name,
          'generation' => $run->generation,
          'event' => $kind,
          'exception' => \get_class($failure),
        ],
      );
    };
  }
}
