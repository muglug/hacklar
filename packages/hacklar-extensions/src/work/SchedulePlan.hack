namespace Hacklar;

use namespace HH\Lib\{C, Vec};
type ScheduledJob = shape(
    'job' => string,
    'payload' => string,
    'interval' => int,
    'cron' => ?\Hacklar\CronExpression,
    'description' => string,
    'when' => ?(function(int): bool),
    'blocking' => bool,
    'one_server' => bool,
);

type ScheduleOptions = shape(
    ?'timezone' => string,
    ?'when' => (function(int): bool),
    ?'skip' => (function(int): bool),
    ?'blocking' => bool,
    ?'on_one_server' => bool,
    ?'overlap_ttl' => int,
    ?'before' => (function(): Awaitable<void>),
    ?'after' => (function(?\Throwable): Awaitable<void>),
    ?'after_result' => (function(\Hacklar\ScheduleResult): Awaitable<void>),
    ?'on_success' => (function(\Hacklar\ScheduleResult): Awaitable<void>),
    ?'on_failure' => (function(\Hacklar\ScheduleResult): Awaitable<void>),
);

type ScheduleAction = shape(
    'run' => (function(): Awaitable<
        (int, ?\Illuminate\Contracts\Process\ProcessResult),
    >),
    'options' => \Hacklar\ScheduleOptions,
);

type ScheduleAdmission = shape(
    'action' => ?\Hacklar\ScheduleAction,
    'lock' => ?\Illuminate\Cache\DatabaseLock,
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
        public ?\Illuminate\Contracts\Process\ProcessResult $process = null,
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
        public \Hacklar\ScheduleEventKind $kind,
        public string $name,
        public string $description,
        public ?\Hacklar\ScheduleResult $result = null,
        public ?\Hacklar\ScheduleSkipReason $reason = null,
    ) {}
}

final class ScheduleTickReport {
    public vec<string> $ran = vec[];
    public vec<\Hacklar\ScheduleResult> $results = vec[];
    public vec<\Hacklar\ScheduleFailure> $failures = vec[];
    public bool $hasDueSubMinute = false;
}

final class SchedulePlan {
    private dict<string, \Hacklar\ScheduleAction> $actions = dict[];
    private dict<string, \Hacklar\ScheduledJob> $entries = dict[];
    private dict<string, int> $lastRun = dict[];
    private \Illuminate\Events\Dispatcher<\Hacklar\ScheduleEvent> $lifecycle;

    public function __construct(
        ?\Illuminate\Events\Dispatcher<\Hacklar\ScheduleEvent> $events = null,
    ) {
        $this->lifecycle = $events ??
            new \Illuminate\Events\Dispatcher<\Hacklar\ScheduleEvent>();
    }

    public function events(
    ): \Illuminate\Events\Dispatcher<\Hacklar\ScheduleEvent> {
        return $this->lifecycle;
    }

    public function call(
        string $name,
        arraykey $frequency,
        (function(): Awaitable<void>) $run,
        \Hacklar\ScheduleOptions $options = shape(),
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
        (function(): Awaitable<
            (int, ?\Illuminate\Contracts\Process\ProcessResult),
        >) $run,
        \Hacklar\ScheduleOptions $options,
    ): void {
        $ttl = $options['overlap_ttl'] ?? 0;
        invariant($ttl >= 0, 'Expected a nonnegative overlap lease');
        $when = $options['when'] ?? null;
        $blocking = $options['blocking'] ?? false;
        if ($frequency is int)
            $this->every(
                $name,
                $frequency,
                '',
                '',
                $when,
                $blocking,
                $options['on_one_server'] ?? false,
            );
        else
            $this->cron(
                $name,
                $frequency,
                $options['timezone'] ?? 'UTC',
                '',
                '',
                $when,
                $blocking,
                $options['on_one_server'] ?? false,
            );
        $this->actions[$name] = shape('run' => $run, 'options' => $options);
    }

    public function command(
        string $name,
        arraykey $frequency,
        \Illuminate\Console\Application $console,
        vec<string> $args,
        \Hacklar\ScheduleOptions $options = shape(),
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
        \Illuminate\Process\PendingProcess $process,
        \Illuminate\Process\ProcessCommand $command,
        ?(function(string, string): void) $output = null,
        \Hacklar\ScheduleOptions $options = shape(),
    ): void {
        $this->action(
            $name,
            $frequency,
            async () ==> {
                $result = await $process->run($command, $output);
                return tuple($result->exitCode() ?? -1, $result);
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
        bool $oneServer = false,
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
            'one_server' => $oneServer,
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
        bool $oneServer = false,
    ): void {
        $this->add($name, shape(
            'job' => $job,
            'payload' => $payload,
            'interval' => 60,
            'cron' => new \Hacklar\CronExpression($expression, $zone),
            'description' => $expression.' '.$zone,
            'when' => $when,
            'blocking' => $blocking,
            'one_server' => $oneServer,
        ));
    }
    private function add(string $name, \Hacklar\ScheduledJob $entry): void {
        invariant(
            $name !== '' && !C\contains_key($this->entries, $name),
            'Duplicate or empty schedule name',
        );
        $this->entries[$name] = $entry;
    }
    public function listing(): dict<string, string> {
        return
            \HH\Lib\Dict\map($this->entries, $entry ==> $entry['description']);
    }

    public function hasSubMinuteTasks(): bool {
        return C\any($this->entries, $entry ==> $entry['interval'] < 60);
    }

    public async function tick(
        \Illuminate\Database\Connection $db,
        \Hacklar\JobQueue $jobs,
        int $now,
        bool $concurrent = false,
    ): Awaitable<vec<string>> {
        $report = await $this->tickReport($db, $jobs, $now, false, $concurrent);
        $failure = $report->failures[0] ?? null;
        if ($failure is nonnull) throw $failure->error;
        return $report->ran;
    }

    public async function tickReport(
        \Illuminate\Database\Connection $db,
        \Hacklar\JobQueue $jobs,
        int $now,
        bool $subMinuteOnly = false,
        bool $concurrent = false,
    ): Awaitable<\Hacklar\ScheduleTickReport> {
        $schedule = new \Hacklar\Schedule($db);
        $report = new \Hacklar\ScheduleTickReport();
        $running = vec[];
        $parts = vec[];
        foreach ($this->entries as $name => $entry) {
            if ($subMinuteOnly && $entry['interval'] >= 60) continue;
            if (
                $subMinuteOnly &&
                $now - ($this->lastRun[$name] ?? 0) < $entry['interval']
            ) {
                $report->hasDueSubMinute = true;
                continue;
            }
            $part = $concurrent ? new \Hacklar\ScheduleTickReport() : $report;
            if ($concurrent) $parts[] = $part;
            $admission = await $this->start(
                $db,
                $schedule,
                $jobs,
                $now,
                $name,
                $entry,
                $part,
            );
            if ($admission is null) continue;
            $this->lastRun[$name] = $now;
            // The async body starts eagerly. A barrier waits for this task only.
            $work =
                $this->settle($part, $name, $entry['description'], $admission);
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
        \Illuminate\Database\Connection $db,
        \Hacklar\Schedule $schedule,
        \Hacklar\JobQueue $jobs,
        int $now,
        string $name,
        \Hacklar\ScheduledJob $entry,
        \Hacklar\ScheduleTickReport $report,
    ): Awaitable<?\Hacklar\ScheduleAdmission> {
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
                ($when is nonnull && !$when($now)) ||
                ($skip is nonnull && $skip($now))
            ) {
                await $this->skipped(
                    $report,
                    $name,
                    $description,
                    \Hacklar\ScheduleSkipReason::PREDICATE,
                );
                return null;
            }
            if ($interval < 60) $report->hasDueSubMinute = true;

            $stage = 'claim';
            if (!$entry['one_server']) {
                $claimed = true;
                if ($action is null) {
                    $started = \clock_gettime_ns(\CLOCK_MONOTONIC);
                    await $jobs->push($entry['job'], $entry['payload']);
                    $elapsed = \clock_gettime_ns(\CLOCK_MONOTONIC) - $started;
                }
            } else if ($action is null) {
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
                    \Hacklar\ScheduleSkipReason::CLAIMED,
                );
                return null;
            }

            $ttl = $action['options']['overlap_ttl'] ?? 0;
            if ($ttl > 0) {
                $stage = 'overlap';
                $lock = new \Illuminate\Cache\DatabaseLock(
                    $db,
                    'cache_locks',
                    'schedule:'.$name,
                    $ttl,
                );
                if (!await $lock->acquire()) $lock = null;
                if ($lock is null) {
                    await $this->skipped(
                        $report,
                        $name,
                        $description,
                        \Hacklar\ScheduleSkipReason::OVERLAP,
                    );
                    return null;
                }
            }
        } catch (\Throwable $error) {
            $report->failures[] =
                new \Hacklar\ScheduleFailure($name, $stage, $error);
            $failed = new \Hacklar\ScheduleResult(
                $name,
                $description,
                $error,
                null,
                0,
            );
            $report->results[] = $failed;
            await $this->emit(
                $report,
                new \Hacklar\ScheduleEvent(
                    \Hacklar\ScheduleEventKind::FAILED,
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
            new \Hacklar\ScheduleEvent(
                \Hacklar\ScheduleEventKind::STARTING,
                $name,
                $description,
            ),
        );
        return shape(
            'action' => $action,
            'lock' => $lock,
            'dispatch_ns' => $elapsed,
        );
    }

    private async function settle(
        \Hacklar\ScheduleTickReport $report,
        string $name,
        string $description,
        \Hacklar\ScheduleAdmission $admission,
    ): Awaitable<void> {
        $action = $admission['action'];
        if ($action is null) {
            $result = new \Hacklar\ScheduleResult(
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
            new \Hacklar\ScheduleEvent(
                \Hacklar\ScheduleEventKind::FINISHED,
                $name,
                $description,
                $result,
            ),
        );
        if (!$succeeded) {
            await $this->emit(
                $report,
                new \Hacklar\ScheduleEvent(
                    \Hacklar\ScheduleEventKind::FAILED,
                    $name,
                    $description,
                    $result,
                ),
            );
        }
    }

    private async function runAction(
        \Hacklar\ScheduleTickReport $report,
        string $name,
        string $description,
        \Hacklar\ScheduleAction $action,
        ?\Illuminate\Cache\DatabaseLock $lock,
    ): Awaitable<\Hacklar\ScheduleResult> {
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
                        $code === 0,
                        'Scheduled program failed (%d): %s',
                        $code,
                        $process->errorOutput(),
                    );
                } else {
                    invariant(
                        $code === 0,
                        'Scheduled command exited with %d',
                        $code,
                    );
                }
            } catch (\Throwable $failure) {
                $report->failures[] =
                    new \Hacklar\ScheduleFailure($name, $stage, $failure);
                $error = $failure;
            }

            $duration = \clock_gettime_ns(\CLOCK_MONOTONIC) - $started;
            $outcome = new \Hacklar\ScheduleResult(
                $name,
                $description,
                $error,
                $exitCode,
                $duration,
                $process,
            );
            $after = $options['after'] ?? null;
            $hooks = dict[
                'after' =>
                    $after is null ? null : ($_result ==> $after($error)),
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
                    $report->failures[] =
                        new \Hacklar\ScheduleFailure($name, $stage, $failure);
                    $error ??= $failure;
                }
            }
        } finally {
            if ($lock is nonnull) {
                try {
                    await $lock->release();
                } catch (\Throwable $failure) {
                    $report->failures[] = new \Hacklar\ScheduleFailure(
                        $name,
                        'release',
                        $failure,
                    );
                    $error ??= $failure;
                }
            }
        }
        return new \Hacklar\ScheduleResult(
            $name,
            $description,
            $error,
            $exitCode,
            $duration,
            $process,
        );
    }

    private function skipped(
        \Hacklar\ScheduleTickReport $report,
        string $name,
        string $description,
        \Hacklar\ScheduleSkipReason $reason,
    ): Awaitable<void> {
        return $this->emit(
            $report,
            new \Hacklar\ScheduleEvent(
                \Hacklar\ScheduleEventKind::SKIPPED,
                $name,
                $description,
                null,
                $reason,
            ),
        );
    }

    private function emit(
        \Hacklar\ScheduleTickReport $report,
        \Hacklar\ScheduleEvent $event,
    ): Awaitable<void> {
        return $this->lifecycle->dispatchSafely($event, $error ==> {
            $report->failures[] = new \Hacklar\ScheduleFailure(
                $event->name,
                'listener:'.(string)$event->kind,
                $error,
            );
        });
    }
}
