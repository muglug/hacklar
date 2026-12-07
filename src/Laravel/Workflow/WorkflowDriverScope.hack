namespace Laravel\Workflow;

use namespace HH\Lib\{C, Math, Str};
final class WorkflowDriverScope {
    private dict<string, \Hacklar\SerialQueue> $journalQueues = dict[];
    private ?\Laravel\Workflow\WorkflowStepTrace $trace;

    public function __construct(
        private \Laravel\Workflow\WorkflowDriver $driver,
        private string $runId,
        private string $lease,
        private int $generation,
    ) {
        $this->trace = $driver is \Laravel\Workflow\MemoryWorkflowDriver
            ? $driver->stepTrace($runId)
            : null;
    }

    public function guard(): Awaitable<void> {
        return $this->driver->guard($this->runId, $this->lease);
    }

    private function journal(string $key): Awaitable<?string> {
        return $this->driver->journal($this->runId, $this->lease, $key);
    }

    private function record(string $key, string $value): Awaitable<string> {
        return $this->driver->record($this->runId, $this->lease, $key, $value);
    }

    private function serialize<T>(
        string $key,
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $queue = $this->journalQueues[$key] ?? new \Hacklar\SerialQueue();
        $this->journalQueues[$key] = $queue;
        return $queue->run($work);
    }

    public function remember(
        string $key,
        (function(): Awaitable<string>) $action,
    ): Awaitable<string> {
        return $this->serialize($key, async () ==> {
            $saved = await $this->journal($key);
            if ($saved is nonnull) return $saved;
            $value = await $action();
            return await $this->record($key, $value);
        });
    }

    public async function step(
        string $key,
        string $name,
        string $kind,
        (function(): Awaitable<string>) $action,
    ): Awaitable<string> {
        $trace = $this->trace;
        if ($trace is null) return await $this->remember($key, $action);
        $value = await $this->remember($key, async () ==> {
            $replacement = $trace->replacement($name);
            if ($replacement is nonnull) return $replacement;
            $trace->begin($key, $name, $kind);
            try {
                return await $action();
            } catch (\Throwable $failure) {
                if (
                    $failure is \Laravel\Workflow\WorkflowCancelled ||
                    $failure is \Laravel\Workflow\WorkflowLeaseLost ||
                    $failure is \Hacklar\DeleteJob
                ) throw $failure;
                await $this->guard();
                if ($failure is \Laravel\Workflow\WorkflowSuspended)
                    $trace->suspend($key, $failure->resumeAt);
                else if ($failure is \Hacklar\ReleaseJob)
                    $trace->suspend($key, $this->after($failure->delay));
                else $trace->fail($key, $failure->getMessage());
                throw $failure;
            }
        });
        $trace->complete($key, $name, $kind, $value);
        return $value;
    }

    public function retry(
        string $key,
        string $name,
        (function(\Laravel\Workflow\StepAttempt): Awaitable<string>) $action,
        int $tries,
        vec<int> $backoff,
        ?int $timeoutMs,
    ): Awaitable<string> {
        return $this->serialize($key, async () ==> {
            $result = await $this->journal($key);
            if ($result is nonnull) return $result;
            $trace = $this->trace;
            $replacement = $trace?->replacement($name);
            if ($trace is nonnull && $replacement is nonnull) {
                $saved = await $this->record($key, $replacement);
                $trace->complete($key, $name, 'retry', $saved);
                return $saved;
            }
            for ($attempt = 1; $attempt <= $tries; $attempt++) {
                $attemptKey = \hash(
                    'sha256',
                    $key."\0".(string)$this->generation."\0".(string)$attempt,
                ) as string;
                $saved = await $this->journal($attemptKey);
                if ($saved is null) {
                    $trace?->begin($key, $name, 'retry');
                    $deadline = $timeoutMs is null
                        ? null
                        : (float)\microtime(true) + $timeoutMs / 1000.0;
                    $result = null;
                    $message = null;
                    $resumeAt = null;
                    try {
                        $value = await $action(shape(
                            'key' => $key,
                            'attempt' => $attempt,
                            'deadline' => $deadline,
                        ));
                        if (
                            $deadline is nonnull &&
                            \microtime(true) >= $deadline
                        )
                            throw
                                new \RuntimeException('Step deadline exceeded');
                        $result = $value;
                    } catch (\Throwable $failure) {
                        if (
                            $trace is nonnull &&
                            $failure is \Laravel\Workflow\WorkflowSuspended
                        ) {
                            await $this->guard();
                            $trace->suspend($key, $failure->resumeAt);
                        }
                        if (
                            $failure is \Laravel\Workflow\WorkflowSuspended ||
                            $failure is \Laravel\Workflow\WorkflowCancelled ||
                            $failure is \Laravel\Workflow\WorkflowLeaseLost
                        ) throw $failure;
                        $message = $failure->getMessage();
                        if (
                            $failure
                                is \Laravel\Workflow\PermanentStepFailure ||
                            $attempt === $tries
                        ) {
                            $saved = 'failed:'.$message;
                        } else {
                            $delay = $failure is \Laravel\Workflow\RetryAfter
                                ? $failure->seconds
                                : $backoff[
                                    Math\minva($attempt, C\count($backoff)) - 1
                                ];
                            $resumeAt = $this->after($delay);
                            $saved = 'wait:'.(string)$resumeAt;
                        }
                    }
                    if ($result is nonnull) {
                        $result = await $this->record($key, $result);
                        $trace?->complete($key, $name, 'retry', $result);
                        return $result;
                    }
                    $saved = await $this->record($attemptKey, $saved as string);
                    $trace?->fail($key, $message as nonnull, $resumeAt);
                }
                if (Str\starts_with($saved, 'failed:'))
                    throw new \Laravel\Workflow\PermanentStepFailure(
                        Str\slice($saved, 7),
                    );
                if ($attempt === $tries)
                    throw new \Laravel\Workflow\PermanentStepFailure(
                        'Workflow retry attempts exhausted',
                    );
                $resume =
                    \Hacklar\Value::integer(Str\strip_prefix($saved, 'wait:'));
                if ($resume > $this->driver->timestamp())
                    throw new \Laravel\Workflow\WorkflowSuspended($resume);
            }
            invariant_violation('Workflow retry attempts exhausted');
        });
    }

    public async function sleep(string $key, int $seconds): Awaitable<void> {
        $until = \Hacklar\Value::integer(
            await $this->remember(
                $key,
                async () ==> (string)$this->after($seconds),
            ),
        );
        if ($until > $this->driver->timestamp())
            throw new \Laravel\Workflow\WorkflowSuspended($until);
    }

    private function after(int $seconds): int {
        $now = $this->driver->timestamp();
        invariant(
            $seconds >= 0 && $seconds <= \PHP_INT_MAX - $now,
            'Invalid workflow deadline',
        );
        return $now + $seconds;
    }

    private function read(
        \Laravel\Workflow\WorkflowWait $wait,
        ?int $deadline = null,
    ): Awaitable<?string> {
        return $this->driver->read(
            $this->runId,
            $this->lease,
            $wait['kind'],
            $wait['name'],
            $wait['position'],
            $deadline,
        );
    }

    public async function wait(
        \Laravel\Workflow\WorkflowWait $wait,
    ): Awaitable<string> {
        $value = await $this->read($wait);
        if ($value is null)
            throw new \Laravel\Workflow\WorkflowSuspended(
                $this->after(5),
                vec[$wait],
            );
        return $value;
    }

    public async function waitWithin(
        string $readId,
        int $seconds,
        \Laravel\Workflow\WorkflowWait $wait,
    ): Awaitable<?string> {
        invariant($seconds >= 0, 'Invalid workflow read timeout');
        $until = \Hacklar\Value::integer(
            await $this->remember(
                $this->key('read-deadline', $readId),
                async () ==> (string)$this->after($seconds),
            ),
        );
        $wait['deadline'] = $until;
        $outcome = await $this->remember(
            $this->key('read-outcome', $readId),
            async () ==> {
                $value = await $this->read($wait, $until);
                if ($value is nonnull) return 'v'.$value;
                if ($this->driver->timestamp() < $until)
                    throw new \Laravel\Workflow\WorkflowSuspended(
                        Math\minva($until, $this->after(5)),
                        vec[$wait],
                    );
                return '';
            },
        );
        return $outcome === '' ? null : Str\slice($outcome, 1);
    }

    public async function token(
        string $readId,
        ?int $seconds,
        \Laravel\Workflow\WorkflowWait $wait,
    ): Awaitable<?string> {
        $key = $this->key('read-outcome', $readId);
        $saved = await $this->journal($key);
        if ($saved is nonnull) {
            if ($saved === '' && $seconds is null)
                throw new \Laravel\Workflow\PermanentStepFailure(
                    'This token read previously timed out',
                );
            return $saved === '' ? null : Str\slice($saved, 1);
        }
        try {
            await $this->driver
                ->claimToken($this->runId, $this->lease, $wait['name']);
        } catch (\Laravel\Workflow\WorkflowTokenOwned $conflict) {
            throw new \Laravel\Workflow\PermanentStepFailure(
                $conflict->getMessage(),
                0,
                $conflict,
            );
        }
        if ($seconds is nonnull)
            return await $this->waitWithin($readId, $seconds, $wait);
        $outcome = await $this->remember(
            $key,
            async () ==> 'v'.(await $this->wait($wait)),
        );
        return Str\slice($outcome, 1);
    }

    public function attribute(string $key, string $value): Awaitable<void> {
        return
            $this->driver->attribute($this->runId, $this->lease, $key, $value);
    }

    public async function deliver(
        string $kind,
        string $name,
        string $value,
        ?string $requestKey = null,
    ): Awaitable<void> {
        $result = await $this->driver->deliver(
            $kind,
            $name,
            $value,
            $this->runId,
            $requestKey,
            null,
            $this->lease,
        );
        if (
            $result['status'] ===
                \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND
        )
            throw new \Laravel\Workflow\WorkflowCancelled();
    }

    private function key(string $kind, string $name): string {
        return \hash('sha256', $this->runId."\0".$kind."\0".$name) as string;
    }
}
