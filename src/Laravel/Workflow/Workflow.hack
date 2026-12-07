namespace Laravel\Workflow;
type WorkflowWait = shape(
    'kind' => string,
    'key' => string,
    'name' => string,
    'position' => int,
    ?'deadline' => int,
);

final class WorkflowSuspended extends \Exception {
    public function __construct(
        public int $resumeAt,
        public vec<\Laravel\Workflow\WorkflowWait> $waits = vec[],
    ) {
        parent::__construct('Workflow suspended');
    }
}

final class PermanentStepFailure extends \RuntimeException {}
final class RetryAfter extends \RuntimeException {
    public function __construct(public int $seconds, string $reason) {
        invariant($seconds >= 0, 'Invalid retry delay');
        parent::__construct($reason);
    }
}
type StepAttempt =
    shape('key' => string, 'attempt' => int, 'deadline' => ?float);

final class Workflow {
    public \Illuminate\Log\Context\Repository $context;
    private keyset<string> $tokenReads = keyset[];
    private ?\Laravel\Workflow\WorkflowDriverScope $driverScope = null;

    public function __construct(
        private \Illuminate\Database\Connection $db,
        public string $id,
        private bool $tracked = false,
        private ?int $expectedRetry = null,
        ?\Illuminate\Log\Context\Repository $context = null,
        private ?\Laravel\Workflow\WorkflowLease $lease = null,
        ?\Laravel\Workflow\WorkflowDriver $driver = null,
        ?string $driverLease = null,
    ) {
        $this->context = $context ?? new \Illuminate\Log\Context\Repository();
        if ($driver is nonnull) {
            invariant(
                $tracked && $lease is null && $driverLease is nonnull,
                'A driver workflow needs a tracked run and a driver lease',
            );
            $this->driverScope = new \Laravel\Workflow\WorkflowDriverScope(
                $driver,
                $id,
                $driverLease,
                $expectedRetry ?? 0,
            );
        }
    }

    private function key(string $kind, string $name): string {
        return \hash('sha256', $this->id."\0".$kind."\0".$name) as string;
    }

    private async function checkLease(\Hacklar\Executor $db): Awaitable<void> {
        $lease = $this->lease;
        if ($lease is nonnull) await $lease->check($db);
    }

    private async function checkRun(
        \Hacklar\Executor $db,
    ): Awaitable<\Hacklar\RawRow> {
        return (
            await \Laravel\Workflow\WorkflowRuns::checkContext(
                $db,
                $this->id,
                $this->expectedRetry,
                $this->lease,
            )
        ) as nonnull;
    }

    private function requireSql(): void {
        invariant(
            $this->driverScope is null,
            'Workflow step transactions require SQL',
        );
    }

    public function supportsTransactionalSteps(): bool {
        return $this->driverScope is null;
    }

    // The checkpoint and writes made through $tx commit or roll back together.
    private async function remember(
        string $key,
        (function(\Hacklar\Transaction): Awaitable<string>) $action,
    ): Awaitable<string> {
        return await $this->db->transaction(
            async $tx ==> {
                if ($this->tracked) {
                    await $this->checkRun($tx);
                    await \Laravel\Workflow\WorkflowRuns::owns(
                        $tx,
                        $this->id,
                        'checkpoint',
                        $key,
                    );
                }
                $mysql = $tx->dialect() === \Hacklar\Dialect::MYSQL;
                await $tx->execute(
                    \Hacklar\Sql::raw(
                        'INSERT INTO lara_checkpoints (id) VALUES ',
                    )
                        ->then(\Hacklar\Sql::value($key)->parens())
                        ->then(
                            $mysql
                                ? \Hacklar\Sql::raw(
                                    ' ON DUPLICATE KEY UPDATE id = id',
                                )
                                : \Hacklar\Sql::raw(
                                    ' ON CONFLICT(id) DO NOTHING',
                                ),
                        ),
                );
                $select = \Hacklar\Sql::raw(
                    'SELECT result FROM lara_checkpoints WHERE id = ',
                )
                    ->then(\Hacklar\Sql::value($key));
                $row = await $tx->execute(
                    $mysql
                        ? $select->then(\Hacklar\Sql::raw(' FOR UPDATE'))
                        : $select,
                );
                $saved = $row['rows'][0]['result'] ?? null;
                if ($saved is string) return $saved;
                $value = await $action($tx);
                await $this->checkLease($tx);
                await $tx->execute(
                    \Hacklar\Sql::raw('UPDATE lara_checkpoints SET result = ')
                        ->then(\Hacklar\Sql::value($value))
                        ->then(\Hacklar\Sql::raw(' WHERE id = '))
                        ->then(\Hacklar\Sql::value($key)),
                );
                return $value;
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }
    public async function step(
        string $name,
        (function(\Hacklar\Transaction): Awaitable<string>) $action,
    ): Awaitable<string> {
        $this->requireSql();
        $key = $this->key('step', $name);
        if (!$this->tracked) return await $this->remember($key, $action);
        $started = \time();
        try {
            return await $this->remember($key, async $tx ==> {
                $result = await $action($tx);
                await $this->recordSimple(
                    $tx,
                    $key,
                    $name,
                    'step',
                    $started,
                    null,
                );
                return $result;
            });
        } catch (\Throwable $failure) {
            await $this->recordFailure($key, $name, 'step', $started, $failure);
            throw $failure;
        }
    }

    public function valueStep(
        string $name,
        (function(): Awaitable<string>) $action,
    ): Awaitable<string> {
        $scope = $this->driverScope;
        return $scope is null
            ? $this->step($name, $_ ==> $action())
            : $scope->step($this->key('step', $name), $name, 'step', $action);
    }

    private async function recordSimple(
        \Hacklar\Transaction $tx,
        string $key,
        string $name,
        string $kind,
        int $started,
        ?string $error,
    ): Awaitable<void> {
        $previous = await \Laravel\Workflow\WorkflowRuns::stepState(
            $tx,
            $this->id,
            $key,
        );
        if (($previous['status'] ?? null) === 'completed') return;
        await \Laravel\Workflow\WorkflowRuns::recordStep(
            $tx,
            $this->id,
            $key,
            shape(
                'name' => $name,
                'kind' => $kind,
                'generation' => $previous['generation'] ?? 0,
                'attempts' => ($previous['attempts'] ?? 0) + 1,
                'status' => $error is null ? 'completed' : 'failed',
                'started_at' => $previous['started_at'] ?? $started,
                'resume_at' => null,
                'error' => $error,
            ),
        );
    }

    private async function recordFailure(
        string $key,
        string $name,
        string $kind,
        int $started,
        \Throwable $failure,
    ): Awaitable<void> {
        if (
            !$this->tracked ||
            $failure is \Laravel\Workflow\WorkflowSuspended ||
            $failure is \Laravel\Workflow\WorkflowCancelled ||
            $failure is \Laravel\Workflow\WorkflowLeaseLost ||
            $failure is \Hacklar\ReleaseJob
        ) return;
        await $this->db->transaction(
            async $tx ==> {
                await $this->checkRun($tx);
                await $this->recordSimple(
                    $tx,
                    $key,
                    $name,
                    $kind,
                    $started,
                    $failure->getMessage(),
                );
                await $this->checkLease($tx);
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }
    // External effects cannot share the SQL transaction. Use the stable key
    // in the external request so retries can reuse its result after a crash.
    public async function externalStep(
        string $name,
        (function(string): Awaitable<string>) $action,
    ): Awaitable<string> {
        $key = $this->key('external-step', $name);
        $scope = $this->driverScope;
        if ($scope is nonnull)
            return await $scope->step(
                $key,
                $name,
                'external',
                () ==> $action($key),
            );
        $guard = await \Illuminate\Cache\Lock::acquire(
            $this->db,
            'workflow:step:'.$key,
            60,
        );
        if ($guard is null)
            throw new \Laravel\Workflow\WorkflowSuspended(\time() + 5);
        try {
            if ($this->tracked) await $this->checkRun($this->db);
            $saved = await $this->readCheckpoint($this->db, $key);
            if ($saved is nonnull) return $saved;
            $started = \time();
            try {
                $value = await $action($key);
                return await $this->remember($key, async $tx ==> {
                    if ($this->tracked)
                        await $this->recordSimple(
                            $tx,
                            $key,
                            $name,
                            'external',
                            $started,
                            null,
                        );
                    return $value;
                });
            } catch (\Throwable $failure) {
                await $this->recordFailure(
                    $key,
                    $name,
                    'external',
                    $started,
                    $failure,
                );
                throw $failure;
            }
        } finally {
            await $guard->release();
        }
    }

    public async function parallel(
        dict<string, (function(): Awaitable<string>)> $branches,
        int $limit,
    ): Awaitable<dict<string, string>> {
        $scope = $this->driverScope;
        if ($scope is nonnull) await $scope->guard();
        $settle = \HH\Lib\Dict\map(
            $branches,
            $branch ==> async () ==> {
                try {
                    return tuple(await $branch(), null);
                } catch (\Throwable $error) {
                    return tuple(null, $error);
                }
            },
        );
        $results = await \Laravel\Task\Tasks::run($settle, $limit);
        $resumeAt = null;
        $waits = vec[];
        $values = dict[];
        foreach ($results as $name => list($value, $error)) {
            if ($error is \Laravel\Workflow\WorkflowSuspended) {
                $resumeAt = \HH\Lib\Math\minva(
                    $resumeAt ?? $error->resumeAt,
                    $error->resumeAt,
                );
                foreach ($error->waits as $wait)
                    $waits[] = $wait;
            } else if ($error is nonnull) throw $error;
            else $values[$name] = $value as string;
        }
        if ($resumeAt is nonnull)
            throw new \Laravel\Workflow\WorkflowSuspended($resumeAt, $waits);
        return $values;
    }

    /* HAKANA_IGNORE[UnusedOptionalParameter] Applications can bound portable step attempts. */
    public function retryValueStep(
        string $name,
        (function(\Laravel\Workflow\StepAttempt): Awaitable<string>) $action,
        int $tries = 3,
        vec<int> $backoff = vec[10, 60],
        ?int $timeoutMs = null,
    ): Awaitable<string> {
        $scope = $this->driverScope;
        if ($scope is null)
            return $this->retryStep(
                $name,
                ($_tx, $attempt) ==> $action($attempt),
                $tries,
                $backoff,
                $timeoutMs,
            );
        self::validateRetryPolicy($tries, $backoff, $timeoutMs);
        return $scope->retry(
            $this->key('retry', $name),
            $name,
            $action,
            $tries,
            $backoff,
            $timeoutMs,
        );
    }

    private static function validateRetryPolicy(
        int $tries,
        vec<int> $backoff,
        ?int $timeoutMs,
    ): void {
        invariant(
            $tries > 0 &&
                !\HH\Lib\C\is_empty($backoff) &&
                ($timeoutMs is null || $timeoutMs > 0),
            'Invalid workflow retry policy',
        );
        foreach ($backoff as $delay)
            invariant($delay >= 0, 'Negative backoff');
    }

    // A failed attempt rolls back its own writes while its retry decision is
    // checkpointed. On replay, earlier attempts return their recorded outcome.
    public async function retryStep(
        string $name,
        (function(
            \Hacklar\Transaction,
            \Laravel\Workflow\StepAttempt,
        ): Awaitable<string>) $action,
        int $tries = 3,
        vec<int> $backoff = vec[10, 60],
        ?int $timeoutMs = null,
    ): Awaitable<string> {
        $this->requireSql();
        self::validateRetryPolicy($tries, $backoff, $timeoutMs);
        $key = $this->key('retry', $name);
        $status = self::newRetryStep($name);
        if ($this->tracked)
            $status = await $this->retryState($key, $name, $tries);
        if ($status['status'] === 'completed') {
            $saved = await $this->readCheckpoint(
                $this->db,
                $this->attemptKey(
                    $name,
                    $status['generation'],
                    $status['attempts'],
                ),
            );
            invariant(
                $saved is nonnull && \HH\Lib\Str\starts_with($saved, 'ok:'),
                'Workflow step is missing its result',
            );
            return \HH\Lib\Str\slice($saved, 3);
        }
        if ($status['status'] === 'failed')
            throw new \Laravel\Workflow\PermanentStepFailure(
                $status['error'] ?? 'Workflow step failed',
            );
        $resume = $status['resume_at'];
        if ($resume is nonnull && $resume > \time())
            throw new \Laravel\Workflow\WorkflowSuspended($resume);
        for ($i = $status['attempts'] + 1; $i <= $tries; $i++) {
            $saved = await $this->remember(
                $this->attemptKey($name, $status['generation'], $i),
                async $tx ==> {
                    list($result, $error) = await self::performAttempt(
                        $tx,
                        $action,
                        $key,
                        $i,
                        $tries,
                        $backoff,
                        $timeoutMs,
                    );
                    if ($this->tracked)
                        await \Laravel\Workflow\WorkflowRuns::recordStep(
                            $tx,
                            $this->id,
                            $key,
                            self::attemptStatus($status, $i, $result, $error),
                        );
                    return $result;
                },
            );
            if (\HH\Lib\Str\starts_with($saved, 'ok:'))
                return \HH\Lib\Str\slice($saved, 3);
            if (\HH\Lib\Str\starts_with($saved, 'failed:'))
                throw new \Laravel\Workflow\PermanentStepFailure(
                    \HH\Lib\Str\slice($saved, 7),
                );
            $until = \Hacklar\Value::integer(
                \HH\Lib\Str\strip_prefix($saved, 'wait:'),
            );
            if ($until > \time())
                throw new \Laravel\Workflow\WorkflowSuspended($until);
        }
        invariant_violation('Workflow retry attempts exhausted');
    }

    private static async function performAttempt(
        \Hacklar\Transaction $tx,
        (function(
            \Hacklar\Transaction,
            \Laravel\Workflow\StepAttempt,
        ): Awaitable<string>) $action,
        string $key,
        int $attempt,
        int $tries,
        vec<int> $backoff,
        ?int $timeoutMs,
    ): Awaitable<(string, ?string)> {
        try {
            $result = await $tx->savepoint(async $inner ==> {
                $deadline = $timeoutMs is null
                    ? null
                    : (float)\microtime(true) + $timeoutMs / 1000.0;
                $value = await $action(
                    $inner,
                    shape(
                        'key' => $key,
                        'attempt' => $attempt,
                        'deadline' => $deadline,
                    ),
                );
                if ($deadline is nonnull && \microtime(true) >= $deadline)
                    throw new \RuntimeException('Step deadline exceeded');
                return $value;
            });
            return tuple('ok:'.$result, null);
        } catch (\Laravel\Workflow\WorkflowSuspended $suspend) {
            throw $suspend;
        } catch (\Laravel\Workflow\WorkflowCancelled $cancelled) {
            throw $cancelled;
        } catch (\Laravel\Workflow\WorkflowLeaseLost $lost) {
            throw $lost;
        } catch (\Throwable $failure) {
            $error = $failure->getMessage();
            if (
                $failure is \Laravel\Workflow\PermanentStepFailure ||
                $attempt === $tries
            )
                return tuple('failed:'.$error, $error);
            $delay = $failure is \Laravel\Workflow\RetryAfter
                ? $failure->seconds
                : $backoff[
                    \HH\Lib\Math\minva($attempt, \HH\Lib\C\count($backoff)) - 1
                ];
            return tuple('wait:'.(string)(\time() + $delay), $error);
        }
    }

    private function attemptKey(
        string $name,
        int $generation,
        int $attempt,
    ): string {
        $prefix =
            $generation === 0 ? 'attempt:' : 'attempt:'.(string)$generation.':';
        return $this->key($prefix.(string)$attempt, $name);
    }

    private static function newRetryStep(
        string $name,
    ): \Laravel\Workflow\WorkflowStepState {
        return shape(
            'name' => $name,
            'kind' => 'retry',
            'generation' => 0,
            'attempts' => 0,
            'status' => 'pending',
            'started_at' => \time(),
            'resume_at' => null,
            'error' => null,
        );
    }

    private static function attemptStatus(
        \Laravel\Workflow\WorkflowStepState $state,
        int $attempt,
        string $saved,
        ?string $error = null,
    ): \Laravel\Workflow\WorkflowStepState {
        $state['attempts'] = $attempt;
        if (\HH\Lib\Str\starts_with($saved, 'ok:')) {
            $state['status'] = 'completed';
            $state['resume_at'] = null;
        } else if (\HH\Lib\Str\starts_with($saved, 'failed:')) {
            $state['status'] = 'failed';
            $state['resume_at'] = null;
            $error = \HH\Lib\Str\slice($saved, 7);
        } else {
            $state['status'] = 'waiting';
            $state['resume_at'] = \Hacklar\Value::integer(
                \HH\Lib\Str\strip_prefix($saved, 'wait:'),
            );
        }
        $state['error'] = $error;
        return $state;
    }

    // Generation zero retains the checkpoint keys written before step metadata.
    private function retryState(
        string $key,
        string $name,
        int $tries,
    ): Awaitable<\Laravel\Workflow\WorkflowStepState> {
        return $this->db->transaction(
            async $tx ==> {
                $run = await $this->checkRun($tx);
                $existing = await \Laravel\Workflow\WorkflowRuns::stepState(
                    $tx,
                    $this->id,
                    $key,
                );
                if ($existing is nonnull) {
                    $state = self::atBudget($existing, $tries);
                    if ($state !== $existing) {
                        await \Laravel\Workflow\WorkflowRuns::recordStep(
                            $tx,
                            $this->id,
                            $key,
                            $state,
                        );
                        await $this->checkLease($tx);
                    }
                    return $state;
                }
                $state = self::newRetryStep($name);
                for ($i = 1; ; $i++) {
                    $saved = await $this->readCheckpoint(
                        $tx,
                        $this->attemptKey($name, 0, $i),
                    );
                    if ($saved is null) break;
                    $state = self::attemptStatus($state, $i, $saved);
                    if ($state['status'] !== 'waiting') break;
                }
                $state = self::atBudget($state, $tries);
                if (
                    $state['status'] === 'failed' &&
                    \Hacklar\Value::integer($run['retry_count'] ?? 0) > 0
                ) {
                    $state = self::newRetryStep($name);
                    $state['generation'] = 1;
                }
                await \Laravel\Workflow\WorkflowRuns::recordStep(
                    $tx,
                    $this->id,
                    $key,
                    $state,
                );
                await $this->checkLease($tx);
                return $state;
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private static function atBudget(
        \Laravel\Workflow\WorkflowStepState $state,
        int $tries,
    ): \Laravel\Workflow\WorkflowStepState {
        if ($state['status'] === 'waiting' && $state['attempts'] >= $tries) {
            $state['status'] = 'failed';
            $state['resume_at'] = null;
            $state['error'] ??= 'Workflow retry attempts exhausted';
        }
        return $state;
    }

    public async function sleep(string $name, int $seconds): Awaitable<void> {
        invariant($seconds >= 0, 'Invalid workflow delay');
        $key = $this->key('timer', $name);
        $scope = $this->driverScope;
        if ($scope is nonnull) {
            await $scope->sleep($key, $seconds);
            return;
        }
        $until = (int)(
            await $this->remember(
                $key,
                async $_ ==> (string)(\time() + $seconds),
            )
        );
        if ($until > \time())
            throw new \Laravel\Workflow\WorkflowSuspended($until);
    }
    // Persist the deadline before checking for a message. A suspension rolls
    // back the outcome checkpoint, while a final timeout is replayable.
    public async function timedRead(
        string $readId,
        int $seconds,
        (function(\Hacklar\Transaction, int): Awaitable<?string>) $read,
        ?\Laravel\Workflow\WorkflowWait $wait = null,
    ): Awaitable<?string> {
        $this->requireSql();
        invariant($seconds >= 0, 'Invalid workflow read timeout');
        $until = (int)(
            await $this->remember(
                $this->key('read-deadline', $readId),
                async $_ ==> {
                    $now = \time();
                    invariant(
                        $seconds <= \PHP_INT_MAX - $now,
                        'Workflow read timeout is too large',
                    );
                    return (string)($now + $seconds);
                },
            )
        );
        if ($wait is nonnull) $wait['deadline'] = $until;
        $outcome = await $this->remember(
            $this->key('read-outcome', $readId),
            async $tx ==> {
                $value = await $read($tx, $until);
                if ($value is nonnull) return 'v'.$value;
                if (\time() < $until)
                    throw new \Laravel\Workflow\WorkflowSuspended(
                        \HH\Lib\Math\minva($until, \time() + 5),
                        $wait is null ? vec[] : vec[$wait],
                    );
                return '';
            },
        );
        return $outcome === '' ? null : \HH\Lib\Str\slice($outcome, 1);
    }
    public function attribute(string $key, string $value): Awaitable<void> {
        invariant($this->tracked, 'Attributes require a tracked workflow');
        $scope = $this->driverScope;
        if ($scope is nonnull) return $scope->attribute($key, $value);
        return $this->db->transaction(
            async $tx ==> {
                await $this->checkRun($tx);
                await \Laravel\Workflow\WorkflowRuns::attributes(
                    $tx,
                    $this->id,
                    dict[$key => $value],
                );
                await $this->checkLease($tx);
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }
    public function inbox(string $name): \Laravel\Workflow\WorkflowInbox {
        return new \Laravel\Workflow\WorkflowInbox(
            $this->db,
            $this->id,
            $name,
            $this->expectedRetry,
            $this->lease,
            $this->tracked,
            $this->driverScope,
        );
    }

    public function resumeToken(string $name): string {
        invariant($name !== '', 'A workflow token name is required');
        return $this->key('resume-token', $name);
    }

    public function typedResumeToken<<<__Enforceable>> reify T>(
        string $name,
    ): \Laravel\Workflow\TypedWorkflowToken<T> {
        return new \Laravel\Workflow\TypedWorkflowToken<T>(
            $this->resumeToken($name),
        );
    }

    public async function waitForTypedToken<T>(
        \Laravel\Workflow\WorkflowTokenDecoder<T> $token,
    ): Awaitable<T> {
        return $token->decode(await $this->waitForToken($token->name()));
    }

    public async function waitForTypedTokenWithin<T>(
        \Laravel\Workflow\WorkflowTokenDecoder<T> $token,
        int $seconds,
    ): Awaitable<?\Laravel\Workflow\WorkflowTokenValue<T>> {
        $payload = await $this->waitForTokenWithin($token->name(), $seconds);
        return $payload is null
            ? null
            : shape('value' => $token->decode($payload));
    }

    public function typedTokenInbox<T>(
        \Laravel\Workflow\WorkflowTokenDecoder<T> $token,
    ): \Laravel\Workflow\TypedWorkflowTokenInbox<T> {
        return new \Laravel\Workflow\TypedWorkflowTokenInbox(
            $this->tokenInbox($token->name()),
            $token,
        );
    }

    public async function waitForToken(string $token): Awaitable<string> {
        return (await $this->readToken($token, 1, 1, null)) as string;
    }

    public function waitForTokenWithin(
        string $token,
        int $seconds,
    ): Awaitable<?string> {
        return $this->readToken($token, 1, 1, $seconds);
    }

    public function tokenInbox(string $token): \Laravel\Workflow\WorkflowToken {
        return new \Laravel\Workflow\WorkflowToken(
            (int $read, int $position, ?int $seconds) ==>
                $this->readToken($token, $read, $position, $seconds),
        );
    }

    private async function readToken(
        string $token,
        int $read,
        int $position,
        ?int $seconds,
    ): Awaitable<?string> {
        invariant($this->tracked, 'Tokens require a tracked workflow');
        invariant(
            $seconds is null || $seconds >= 0,
            'Invalid workflow read timeout',
        );
        $key = \Laravel\Workflow\WorkflowTokens::key($this->id, $token);
        if ($read === 1) {
            if (\HH\Lib\C\contains($this->tokenReads, $key))
                throw new \Laravel\Workflow\PermanentStepFailure(
                    'A workflow token already has a reader',
                );
            $this->tokenReads[] = $key;
        }
        $readId = 'token:'.$key.':'.(string)$read;
        $outcomeKey = $this->key('read-outcome', $readId);
        $wait = shape(
            'kind' => 'token',
            'key' => $key,
            'name' => $token,
            'position' => $position,
        );
        $scope = $this->driverScope;
        if ($scope is nonnull)
            return await $scope->token($readId, $seconds, $wait);

        // Claim before entering a read that can suspend and roll back. A stored
        // outcome still replays after a previous attempt released token ownership.
        $saved = await $this->db->transaction(
            async $tx ==> {
                await $this->checkTokenRun($tx);
                $saved = await $this->readCheckpoint($tx, $outcomeKey);
                if ($saved is nonnull) return $saved;
                try {
                    await \Laravel\Workflow\WorkflowTokens::claim(
                        $tx,
                        $this->id,
                        $token,
                    );
                } catch (\Laravel\Workflow\WorkflowTokenOwned $conflict) {
                    throw new \Laravel\Workflow\PermanentStepFailure(
                        $conflict->getMessage(),
                        0,
                        $conflict,
                    );
                }
                await $this->checkLease($tx);
                return null;
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
        // Journal the immutable ordinal, so a value need not fit in the
        // checkpoint column or use the database text encoding.
        if ($saved is null) {
            if ($seconds is nonnull) {
                $answer = await $this->timedRead(
                    $readId,
                    $seconds,
                    async ($tx, $until) ==> {
                        $value = await \Laravel\Workflow\WorkflowTokens::read(
                            $tx,
                            $this->id,
                            $token,
                            $position,
                            $until,
                        );
                        return $value is null ? null : (string)$position;
                    },
                    $wait,
                );
                $saved = $answer is null ? '' : 'v'.$answer;
            } else {
                $saved = await $this->remember($outcomeKey, async $tx ==> {
                    $value = await \Laravel\Workflow\WorkflowTokens::read(
                        $tx,
                        $this->id,
                        $token,
                        $position,
                    );
                    if ($value is null)
                        throw new \Laravel\Workflow\WorkflowSuspended(
                            \time() + 5,
                            vec[$wait],
                        );
                    return 'v'.(string)$position;
                });
            }
        }
        if ($saved === '') {
            if ($seconds is null)
                throw new \Laravel\Workflow\PermanentStepFailure(
                    'This token read previously timed out',
                );
            return null;
        }
        $recorded = (int)\HH\Lib\Str\slice($saved, 1);
        return await $this->db->transaction(
            async $tx ==> {
                await $this->checkTokenRun($tx);
                $value = await \Laravel\Workflow\WorkflowTokens::read(
                    $tx,
                    $this->id,
                    $token,
                    $recorded,
                );
                invariant(
                    $value is nonnull,
                    'A recorded workflow token value is missing',
                );
                return $value;
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private async function checkTokenRun(
        \Hacklar\Transaction $tx,
    ): Awaitable<void> {
        $run = await $this->checkRun($tx);
        if (
            !\HH\Lib\C\contains(
                keyset['queued', 'running', 'waiting', 'retrying'],
                ($run['state'] ?? '') as string,
            )
        ) throw new \Laravel\Workflow\WorkflowCancelled();
    }

    public async function signal(string $name, string $value): Awaitable<void> {
        $scope = $this->driverScope;
        if ($scope is nonnull) {
            await $scope->deliver('signal', $name, $value);
            return;
        }
        $key = $this->key('signal', $name);
        await $this->remember(
            $key,
            async $tx ==> {
                if ($this->tracked) {
                    $run = await \Laravel\Workflow\WorkflowRuns::find(
                        $tx,
                        $this->id,
                        true,
                    );
                    if ($run is null)
                        throw new \Hacklar\HttpError(404, 'Workflow not found');
                    $state = $run['state'] ?? null;
                    if (
                        $state !== 'running' &&
                        $state !== 'waiting' &&
                        $state !== 'queued'
                    ) throw new \Hacklar\HttpError(409, 'Workflow is closed');
                }
                $received = \time();
                await \Hacklar\Writes::insert(
                    $tx,
                    'lara_workflow_signal_times',
                    vec[dict['id' => $key, 'received_at' => $received]],
                );
                if ($this->tracked)
                    await \Laravel\Workflow\WorkflowRuns::requestWake(
                        $tx,
                        $this->id,
                        'signal',
                        $key,
                        0,
                        $received,
                    );
                return $value;
            },
        );
    }

    private async function readCheckpoint(
        \Hacklar\Executor $db,
        string $key,
        ?int $deadline = null,
    ): Awaitable<?string> {
        $query =
            \Hacklar\Sql::raw('SELECT result FROM lara_checkpoints WHERE id = ')
                ->then(\Hacklar\Sql::value($key));
        if ($deadline is nonnull)
            $query = $query->then(\Hacklar\Sql::raw(
                ' AND NOT EXISTS (SELECT 1 FROM lara_workflow_signal_times t WHERE t.id = lara_checkpoints.id AND t.received_at > ',
            ))
                ->then(\Hacklar\Sql::value($deadline))
                ->then(\Hacklar\Sql::raw(')'));
        $row = (await $db->execute($query))['rows'][0] ?? null;
        return ($row['result'] ?? null) as ?string;
    }
    public function waitWithin(string $name, int $seconds): Awaitable<?string> {
        $key = $this->key('signal', $name);
        $wait = shape(
            'kind' => 'signal',
            'key' => $key,
            'name' => $name,
            'position' => 0,
        );
        $scope = $this->driverScope;
        if ($scope is nonnull)
            return $scope->waitWithin('signal:'.$name, $seconds, $wait);
        return $this->timedRead(
            'signal:'.$name,
            $seconds,
            ($tx, $until) ==> $this->readCheckpoint($tx, $key, $until),
            $wait,
        );
    }
    public async function waitFor(string $name): Awaitable<string> {
        $key = $this->key('signal', $name);
        $wait = shape(
            'kind' => 'signal',
            'key' => $key,
            'name' => $name,
            'position' => 0,
        );
        $scope = $this->driverScope;
        if ($scope is nonnull) return await $scope->wait($wait);
        if ($this->expectedRetry is nonnull || $this->lease is nonnull)
            await $this->checkRun($this->db);
        $value = await $this->readCheckpoint($this->db, $key);
        if (!($value is string))
            throw new \Laravel\Workflow\WorkflowSuspended(
                \time() + 5,
                vec[$wait],
            );
        return $value;
    }
}
