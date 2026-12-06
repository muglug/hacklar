namespace Lara;

use namespace HH\Lib\{C, Vec};

type ScheduledJob = shape(
  'job' => string,
  'payload' => string,
  'interval' => int,
  'cron' => ?CronExpression,
  'description' => string,
  'when' => ?(function(int): bool),
  'blocking' => bool,
);

type ScheduleOptions = shape(
  ?'timezone' => string,
  ?'when' => (function(int): bool),
  ?'skip' => (function(int): bool),
  ?'blocking' => bool,
  ?'overlap_ttl' => int,
  ?'before' => (function(): Awaitable<void>),
  ?'after' => (function(?\Throwable): Awaitable<void>),
  ?'after_result' => (function(ScheduleResult): Awaitable<void>),
  ?'on_success' => (function(ScheduleResult): Awaitable<void>),
  ?'on_failure' => (function(ScheduleResult): Awaitable<void>),
);

type ScheduleAction = shape(
  'run' => (function(): Awaitable<(int, ?ProcessResult)>),
  'options' => ScheduleOptions,
);

type ScheduleAdmission = shape(
  'action' => ?ScheduleAction,
  'lock' => ?CacheLock,
  'dispatch_ns' => int,
);

enum ScheduleEventKind: string {
  STARTING = 'starting';
  FINISHED = 'finished';
  SKIPPED = 'skipped';
  FAILED = 'failed';
}

enum ScheduleSkipReason: string {
  PREDICATE = 'predicate';
  CLAIMED = 'claimed';
  OVERLAP = 'overlap';
}

final class ScheduleResult {
  public function __construct(
    public string $name,
    public string $description,
    public ?\Throwable $error,
    public ?int $exitCode,
    public int $durationNs,
    public ?ProcessResult $process = null,
  ) {}

  public function succeeded(): bool {
    return $this->error is null;
  }
}

final class ScheduleFailure {
  public function __construct(
    public string $name,
    public string $stage,
    public \Throwable $error,
  ) {}
}

final class ScheduleEvent {
  public function __construct(
    public ScheduleEventKind $kind,
    public string $name,
    public string $description,
    public ?ScheduleResult $result = null,
    public ?ScheduleSkipReason $reason = null,
  ) {}
}

final class ScheduleTickReport {
  public vec<string> $ran = vec[];
  public vec<ScheduleResult> $results = vec[];
  public vec<ScheduleFailure> $failures = vec[];
  public bool $hasDueSubMinute = false;
}

final class SchedulePlan {
  private dict<string, ScheduleAction> $actions = dict[];
  private dict<string, ScheduledJob> $entries = dict[];
  private Events<ScheduleEvent> $lifecycle;

  public function __construct(?Events<ScheduleEvent> $events = null) {
    $this->lifecycle = $events ?? new Events<ScheduleEvent>();
  }

  public function events(): Events<ScheduleEvent> {
    return $this->lifecycle;
  }

  public function call(
    string $name,
    arraykey $frequency,
    (function(): Awaitable<void>) $run,
    ScheduleOptions $options = shape(),
  ): void {
    $this->action(
      $name,
      $frequency,
      async () ==> {
        await $run();
        return tuple(0, null);
      },
      $options,
    );
  }

  private function action(
    string $name,
    arraykey $frequency,
    (function(): Awaitable<(int, ?ProcessResult)>) $run,
    ScheduleOptions $options,
  ): void {
    $ttl = $options['overlap_ttl'] ?? 0;
    invariant($ttl >= 0, 'Expected a nonnegative overlap lease');
    $when = $options['when'] ?? null;
    $blocking = $options['blocking'] ?? false;
    if ($frequency is int)
      $this->every($name, $frequency, '', '', $when, $blocking);
    else
      $this->cron(
        $name,
        $frequency,
        $options['timezone'] ?? 'UTC',
        '',
        '',
        $when,
        $blocking,
      );
    $this->actions[$name] = shape('run' => $run, 'options' => $options);
  }

  public function command(
    string $name,
    arraykey $frequency,
    Console $console,
    vec<string> $args,
    ScheduleOptions $options = shape(),
  ): void {
    $this->action(
      $name,
      $frequency,
      async () ==> {
        $code = await $console->run($args);
        return tuple($code, null);
      },
      $options,
    );
  }

  public function program(
    string $name,
    arraykey $frequency,
    ProcessRunner $runner,
    vec<string> $args,
    ProcessOptions $process = shape(),
    ScheduleOptions $options = shape(),
  ): void {
    $this->action(
      $name,
      $frequency,
      async () ==> {
        $result = await $runner->run($args, $process);
        return tuple($result['code'], $result);
      },
      $options,
    );
  }

  public function every(
    string $name,
    int $seconds,
    string $job,
    string $payload,
    ?(function(int): bool) $when = null,
    bool $blocking = false,
  ): void {
    invariant($seconds > 0, 'Expected a positive interval');
    $this->add($name, shape(
      'job' => $job,
      'payload' => $payload,
      'interval' => $seconds,
      'cron' => null,
      'description' => 'every '.(string)$seconds.'s',
      'when' => $when,
      'blocking' => $blocking,
    ));
  }
  public function cron(
    string $name,
    string $expression,
    string $zone,
    string $job,
    string $payload,
    ?(function(int): bool) $when = null,
    bool $blocking = false,
  ): void {
    $this->add($name, shape(
      'job' => $job,
      'payload' => $payload,
      'interval' => 60,
      'cron' => new CronExpression($expression, $zone),
      'description' => $expression.' '.$zone,
      'when' => $when,
      'blocking' => $blocking,
    ));
  }
  private function add(string $name, ScheduledJob $entry): void {
    invariant(
      $name !== '' && !C\contains_key($this->entries, $name),
      'Duplicate or empty schedule name',
    );
    $this->entries[$name] = $entry;
  }
  public function listing(): dict<string, string> {
    return \HH\Lib\Dict\map($this->entries, $entry ==> $entry['description']);
  }

  public function hasSubMinuteTasks(): bool {
    return C\any($this->entries, $entry ==> $entry['interval'] < 60);
  }

  public async function tick(
    Database $db,
    JobQueue $jobs,
    int $now,
    bool $concurrent = false,
  ): Awaitable<vec<string>> {
    $report = await $this->tickReport($db, $jobs, $now, false, $concurrent);
    $failure = $report->failures[0] ?? null;
    if ($failure is nonnull) throw $failure->error;
    return $report->ran;
  }

  public async function tickReport(
    Database $db,
    JobQueue $jobs,
    int $now,
    bool $subMinuteOnly = false,
    bool $concurrent = false,
  ): Awaitable<ScheduleTickReport> {
    $schedule = new Schedule($db);
    $report = new ScheduleTickReport();
    $running = vec[];
    $parts = vec[];
    foreach ($this->entries as $name => $entry) {
      if ($subMinuteOnly && $entry['interval'] >= 60) continue;
      $part = $concurrent ? new ScheduleTickReport() : $report;
      if ($concurrent) $parts[] = $part;
      $admission =
        await $this->start($db, $schedule, $jobs, $now, $name, $entry, $part);
      if ($admission is null) continue;
      // The async body starts eagerly. A barrier waits for this task only.
      $work = $this->settle($part, $name, $entry['description'], $admission);
      if ($concurrent && !$entry['blocking']) $running[] = $work;
      else await $work;
    }
    await Vec\from_async($running);
    foreach ($parts as $part) {
      foreach ($part->ran as $name)
        $report->ran[] = $name;
      foreach ($part->results as $result)
        $report->results[] = $result;
      foreach ($part->failures as $failure)
        $report->failures[] = $failure;
      if ($part->hasDueSubMinute) $report->hasDueSubMinute = true;
    }
    return $report;
  }

  private async function start(
    Database $db,
    Schedule $schedule,
    JobQueue $jobs,
    int $now,
    string $name,
    ScheduledJob $entry,
    ScheduleTickReport $report,
  ): Awaitable<?ScheduleAdmission> {
    $when = $entry['when'];
    $cron = $entry['cron'];
    $interval = $entry['interval'];
    $description = $entry['description'];
    $action = $this->actions[$name] ?? null;
    $skip = $action['options']['skip'] ?? null;
    $stage = 'predicate';
    $lock = null;
    $elapsed = 0;
    try {
      if ($cron is nonnull && !$cron->matches($now)) return null;
      if (
        ($when is nonnull && !$when($now)) || ($skip is nonnull && $skip($now))
      ) {
        await $this->skipped(
          $report,
          $name,
          $description,
          ScheduleSkipReason::PREDICATE,
        );
        return null;
      }
      if ($interval < 60) $report->hasDueSubMinute = true;

      $stage = 'claim';
      if ($action is null) {
        $started = \clock_gettime_ns(\CLOCK_MONOTONIC);
        $claimed = await $schedule->every(
          $name,
          $interval,
          $now,
          $jobs,
          $entry['job'],
          $entry['payload'],
        );
        $elapsed = \clock_gettime_ns(\CLOCK_MONOTONIC) - $started;
      } else {
        $claimed = await $schedule->claim($name, $interval, $now);
      }
      if (!$claimed) {
        await $this->skipped(
          $report,
          $name,
          $description,
          ScheduleSkipReason::CLAIMED,
        );
        return null;
      }

      $ttl = $action['options']['overlap_ttl'] ?? 0;
      if ($ttl > 0) {
        $stage = 'overlap';
        $lock = await CacheLock::acquire($db, 'schedule:'.$name, $ttl);
        if ($lock is null) {
          await $this->skipped(
            $report,
            $name,
            $description,
            ScheduleSkipReason::OVERLAP,
          );
          return null;
        }
      }
    } catch (\Throwable $error) {
      $report->failures[] = new ScheduleFailure($name, $stage, $error);
      $failed = new ScheduleResult($name, $description, $error, null, 0);
      $report->results[] = $failed;
      await $this->emit(
        $report,
        new ScheduleEvent(
          ScheduleEventKind::FAILED,
          $name,
          $description,
          $failed,
        ),
      );
      return null;
    }

    // Queued jobs are already admitted atomically. Run listeners outside
    // that transaction so they can use the same database handle.
    await $this->emit(
      $report,
      new ScheduleEvent(ScheduleEventKind::STARTING, $name, $description),
    );
    return
      shape('action' => $action, 'lock' => $lock, 'dispatch_ns' => $elapsed);
  }

  private async function settle(
    ScheduleTickReport $report,
    string $name,
    string $description,
    ScheduleAdmission $admission,
  ): Awaitable<void> {
    $action = $admission['action'];
    if ($action is null) {
      $result = new ScheduleResult(
        $name,
        $description,
        null,
        0,
        $admission['dispatch_ns'],
      );
    } else {
      $result = await $this->runAction(
        $report,
        $name,
        $description,
        $action,
        $admission['lock'],
      );
    }
    $report->results[] = $result;
    $succeeded = $result->succeeded();
    if ($succeeded) $report->ran[] = $name;
    await $this->emit(
      $report,
      new ScheduleEvent(
        ScheduleEventKind::FINISHED,
        $name,
        $description,
        $result,
      ),
    );
    if (!$succeeded) {
      await $this->emit(
        $report,
        new ScheduleEvent(
          ScheduleEventKind::FAILED,
          $name,
          $description,
          $result,
        ),
      );
    }
  }

  private async function runAction(
    ScheduleTickReport $report,
    string $name,
    string $description,
    ScheduleAction $action,
    ?CacheLock $lock,
  ): Awaitable<ScheduleResult> {
    $options = $action['options'];
    $error = null;
    $exitCode = null;
    $process = null;
    $stage = 'before';
    try {
      $started = \clock_gettime_ns(\CLOCK_MONOTONIC);
      try {
        $before = $options['before'] ?? null;
        if ($before is nonnull) await $before();
        $stage = 'task';
        $run = $action['run'];
        list($code, $process) = await $run();
        if ($code >= 0) $exitCode = $code;
        if ($process is nonnull) {
          invariant(
            !$process['timed_out'] && $code === 0,
            'Scheduled program failed (%d): %s',
            $code,
            $process['stderr'],
          );
        } else {
          invariant($code === 0, 'Scheduled command exited with %d', $code);
        }
      } catch (\Throwable $failure) {
        $report->failures[] = new ScheduleFailure($name, $stage, $failure);
        $error = $failure;
      }

      $duration = \clock_gettime_ns(\CLOCK_MONOTONIC) - $started;
      $outcome = new ScheduleResult(
        $name,
        $description,
        $error,
        $exitCode,
        $duration,
        $process,
      );
      $after = $options['after'] ?? null;
      $hooks = dict[
        'after' => $after is null ? null : ($_result ==> $after($error)),
        'after_result' => $options['after_result'] ?? null,
      ];
      $conditional = $error is null ? 'on_success' : 'on_failure';
      $hooks[$conditional] = $error is null
        ? ($options['on_success'] ?? null)
        : ($options['on_failure'] ?? null);
      foreach ($hooks as $stage => $hook) {
        if ($hook is null) continue;
        try {
          await $hook($outcome);
        } catch (\Throwable $failure) {
          $report->failures[] = new ScheduleFailure($name, $stage, $failure);
          $error ??= $failure;
        }
      }
    } finally {
      if ($lock is nonnull) {
        try {
          await $lock->release();
        } catch (\Throwable $failure) {
          $report->failures[] = new ScheduleFailure($name, 'release', $failure);
          $error ??= $failure;
        }
      }
    }
    return new ScheduleResult(
      $name,
      $description,
      $error,
      $exitCode,
      $duration,
      $process,
    );
  }

  private function skipped(
    ScheduleTickReport $report,
    string $name,
    string $description,
    ScheduleSkipReason $reason,
  ): Awaitable<void> {
    return $this->emit(
      $report,
      new ScheduleEvent(
        ScheduleEventKind::SKIPPED,
        $name,
        $description,
        null,
        $reason,
      ),
    );
  }

  private function emit(
    ScheduleTickReport $report,
    ScheduleEvent $event,
  ): Awaitable<void> {
    return $this->lifecycle->dispatchSafely($event, $error ==> {
      $report->failures[] = new ScheduleFailure(
        $event->name,
        'listener:'.(string)$event->kind,
        $error,
      );
    });
  }
}
