namespace Laravel\Workflow;

use namespace HH\Lib\{C, Regex, SecureRandom, Str, Vec};
type MemoryWorkflowMessage = shape('value' => string, 'at' => int);

final class MemoryWorkflowState {
    public ?string $lease = null;
    public int $until = 0;
    public bool $pending = true;
    public dict<string, \Laravel\Workflow\WorkflowWait> $waits = dict[];
    public keyset<string> $ready = keyset[];
    public dict<string, string> $journal = dict[];
    public dict<string, vec<\Laravel\Workflow\MemoryWorkflowMessage>>
        $messages = dict[];
    public dict<string, dict<string, int>> $requests = dict[];
    public keyset<string> $tokens = keyset[];

    public function __construct(
        public \Laravel\Workflow\DriverRun $run,
        public bool $purge,
        public ?string $key,
        public ?string $unique,
    ) {}
}

// Keep one instance per application. Mutations here run without yielding.
final class MemoryWorkflowDriver implements \Laravel\Workflow\WorkflowDriver {
    private dict<string, \Laravel\Workflow\MemoryWorkflowState> $runs = dict[];
    private dict<string, string> $starts = dict[];
    private dict<string, string> $unique = dict[];
    private dict<string, string> $owners = dict[];
    private keyset<string> $retired = keyset[];
    private dict<string, \Laravel\Workflow\WorkflowStepTrace> $stepTraces =
        dict[];

    public function __construct(private ?\Hacklar\Clock $clock = null) {}

    public function traceSteps(
        string $id,
        \Laravel\Workflow\WorkflowStepTrace $trace,
    ): void {
        invariant(
            C\contains_key($this->runs, $id),
            'Unknown workflow to observe',
        );
        $this->stepTraces[$id] = $trace;
    }

    public function stepTrace(
        string $id,
    ): ?\Laravel\Workflow\WorkflowStepTrace {
        return $this->stepTraces[$id] ?? null;
    }

    public async function start(
        \Laravel\Workflow\DriverStart $start,
    ): Awaitable<string> {
        $id = $start['id'];
        $key = $start['key'];
        $unique = $start['unique'];
        invariant(
            $id !== '' && $start['name'] !== '' && $start['route'] !== '',
            'A workflow start requires an id, a handler, and a route',
        );
        invariant(
            $key !== '' && $unique !== '',
            'A workflow start key cannot be empty',
        );
        if ($unique is nonnull) {
            $existing = $this->unique[$unique] ?? null;
            if ($existing is nonnull) return $existing;
        }
        if ($key is nonnull) {
            $key = self::pair($start['name'], $key);
            $existing = $this->starts[$key] ?? null;
            if ($existing is nonnull) return $existing;
        }
        invariant(
            !C\contains_key($this->runs, $id) &&
                !C\contains($this->retired, $id),
            'Workflow run id has already been used',
        );
        foreach ($start['attributes'] as $label => $value)
            self::validateAttribute($label, $value);
        foreach ($start['tokens'] as $token)
            $this->checkTokenOwner($id, $token);
        $run = new \Laravel\Workflow\MemoryWorkflowState(
            shape(
                'id' => $id,
                'name' => $start['name'],
                'route' => $start['route'],
                'payload' => $start['payload'],
                'context' => $start['context'],
                'state' => 'queued',
                'generation' => 0,
                'physical' => $id,
                'at' => $start['at'],
                'updated_at' => $this->timestamp(),
                'output' => null,
                'error' => null,
                'errors' => 0,
                'attributes' => $start['attributes'],
            ),
            $start['purge'],
            $key,
            $unique,
        );
        $this->runs[$id] = $run;
        if ($key is nonnull) $this->starts[$key] = $id;
        if ($unique is nonnull) $this->unique[$unique] = $id;
        foreach ($start['tokens'] as $token)
            $this->own($run, $token);
        return $id;
    }

    public async function find(
        string $id,
    ): Awaitable<?\Laravel\Workflow\DriverRun> {
        $state = $this->runs[$id] ?? null;
        if ($state is null) return null;
        $run = $state->run;
        $run['waits'] = vec($state->waits);
        return $run;
    }

    public async function claim(
        string $id,
        string $physical,
        int $generation,
        int $ttl,
    ): Awaitable<\Laravel\Workflow\DriverClaim> {
        $now = $this->timestamp();
        $until = self::expires($now, $ttl);
        $state = $this->runs[$id] ?? null;
        if (
            $state is null ||
            !self::active($state) ||
            $physical !== $state->run['physical'] ||
            $generation !== $state->run['generation']
        ) {
            return shape(
                'status' => \Laravel\Workflow\DriverClaimStatus::STALE,
                'run' => null,
                'lease' => null,
            );
        }
        if (
            ($state->lease is nonnull && $state->until > $now) ||
            ($state->run['at'] ?? $now) > $now
        ) {
            return shape(
                'status' => \Laravel\Workflow\DriverClaimStatus::BUSY,
                'run' => $state->run,
                'lease' => null,
            );
        }
        $lease = self::newId();
        $state->lease = $lease;
        $state->until = $until;
        $state->pending = false;
        $state->run['state'] = 'running';
        $state->run['at'] = null;
        $state->run['updated_at'] = $now;
        $state->waits = dict[];
        $state->ready = keyset[];
        return shape(
            'status' => \Laravel\Workflow\DriverClaimStatus::CLAIMED,
            'run' => $state->run,
            'lease' => $lease,
        );
    }

    public async function renew(
        string $id,
        string $lease,
        int $ttl,
    ): Awaitable<bool> {
        $now = $this->timestamp();
        $until = self::expires($now, $ttl);
        $state = $this->runs[$id] ?? null;
        if ($state is null || !self::ownsLease($state, $lease, $now))
            return false;
        $state->until = $until;
        return true;
    }

    public async function release(string $id, string $lease): Awaitable<void> {
        $state = $this->runs[$id] ?? null;
        if (
            $state is nonnull &&
            self::ownsLease($state, $lease, $this->timestamp())
        ) {
            $state->lease = null;
            $state->until = 0;
        }
    }

    public async function guard(string $id, string $lease): Awaitable<void> {
        $this->checked($id, $lease);
    }

    public async function finish(
        string $id,
        string $lease,
        string $state,
        ?string $output,
        ?string $error,
        ?int $at,
        vec<\Laravel\Workflow\WorkflowWait> $waits,
    ): Awaitable<?\Laravel\Workflow\DriverRun> {
        $now = $this->timestamp();
        $run = $this->runs[$id] ?? null;
        if ($run is null || !self::ownsLease($run, $lease, $now)) return null;
        if (self::terminal($state)) {
            return $this->close($run, $state, $output, $error, $now);
        }
        invariant(
            $state === 'waiting' || $state === 'retrying',
            'Invalid workflow transition',
        );
        invariant(
            $state === 'waiting' || $waits === vec[],
            'Only a suspended workflow can register a wait',
        );
        $resume = $at ?? $now;
        $targets = dict[];
        $ready = keyset[];
        foreach ($waits as $wait) {
            self::validatePosition($wait['kind'], $wait['position']);
            $key = self::waitKey($wait);
            $existing = $targets[$key] ?? null;
            $previous = $existing['deadline'] ?? null;
            $deadline = $wait['deadline'] ?? null;
            if (
                $existing is null ||
                (
                    $previous is nonnull &&
                    ($deadline is null || $deadline > $previous)
                )
            )
                $targets[$key] = $wait;
        }
        foreach ($targets as $key => $wait) {
            if (
                self::message(
                    $run,
                    $wait['kind'],
                    $wait['name'],
                    $wait['position'],
                    $wait['deadline'] ?? null,
                ) is nonnull
            ) {
                $resume = $now;
                $ready[] = $key;
            }
        }
        self::schedule($run, $state, $resume, $now);
        $run->waits = $targets;
        $run->ready = $ready;
        $run->run['error'] = $error;
        $run->run['errors'] =
            $state === 'retrying' ? $run->run['errors'] + 1 : 0;
        return $run->run;
    }

    public async function cancel(
        string $id,
        ?string $reason,
    ): Awaitable<?\Laravel\Workflow\DriverRun> {
        $run = $this->runs[$id] ?? null;
        if ($run is null || !self::active($run)) return null;
        return
            $this->close($run, 'cancelled', null, $reason, $this->timestamp());
    }

    public async function retry(string $id, string $route): Awaitable<bool> {
        $run = $this->runs[$id] ?? null;
        if (
            $run is null ||
            $run->run['state'] !== 'failed' ||
            $run->run['route'] !== $route ||
            $run->run['payload'] is null
        ) return false;
        $now = $this->timestamp();
        self::schedule($run, 'queued', $now, $now);
        $run->run['generation']++;
        $run->run['errors'] = 0;
        $run->run['error'] = null;
        return true;
    }

    public async function journal(
        string $id,
        string $lease,
        string $key,
    ): Awaitable<?string> {
        return $this->checked($id, $lease)->journal[$key] ?? null;
    }

    public async function record(
        string $id,
        string $lease,
        string $key,
        string $value,
    ): Awaitable<string> {
        $run = $this->checked($id, $lease);
        $run->journal[$key] ??= $value;
        return $run->journal[$key];
    }

    public async function attribute(
        string $id,
        string $lease,
        string $key,
        string $value,
    ): Awaitable<void> {
        $run = $this->checked($id, $lease);
        self::validateAttribute($key, $value);
        $run->run['attributes'][$key] = $value;
    }

    public async function claimToken(
        string $id,
        string $lease,
        string $token,
    ): Awaitable<void> {
        $run = $this->checked($id, $lease);
        $this->checkTokenOwner($id, $token);
        $this->own($run, $token);
    }

    public async function read(
        string $id,
        string $lease,
        string $kind,
        string $name,
        int $position,
        ?int $deadline = null,
    ): Awaitable<?string> {
        $run = $this->checked($id, $lease);
        self::validatePosition($kind, $position);
        return
            self::message($run, $kind, $name, $position, $deadline)['value'] ??
            null;
    }

    public async function deliver(
        string $kind,
        string $name,
        string $value,
        ?string $id = null,
        ?string $requestKey = null,
        ?string $expectedOwner = null,
        ?string $lease = null,
    ): Awaitable<\Laravel\Workflow\WorkflowTokenResume> {
        invariant($requestKey !== '', 'A workflow delivery id cannot be empty');
        invariant(
            $kind === 'signal' || $kind === 'inbox' || $kind === 'token',
            'Invalid workflow delivery kind',
        );
        if ($kind === 'token') {
            invariant($name !== '', 'A workflow token is required');
            $owner = $this->owners[$name] ?? null;
            if ($id is nonnull && $id !== $owner) return self::notFound();
            $id = $owner;
        }
        if (
            $id is null || ($expectedOwner is nonnull && $id !== $expectedOwner)
        )
            return self::notFound();
        $run = $lease is null
            ? ($this->runs[$id] ?? null)
            : $this->checked($id, $lease);
        if ($run is null) return self::notFound();

        $stream = self::stream($kind, $name);
        $messages = $run->messages[$stream] ?? vec[];
        $requests = $run->requests[$stream] ?? dict[];
        $index = $requestKey is null ? null : ($requests[$requestKey] ?? null);
        $now = $this->timestamp();
        if ($kind === 'signal' && $messages !== vec[]) $index = 0;
        if ($index is null) {
            if (!self::active($run)) return self::notFound();
            $index = C\count($messages);
            $message = shape('value' => $value, 'at' => $now);
            $messages[] = $message;
            if ($requestKey is nonnull) $requests[$requestKey] = $index;
        } else {
            $message = $messages[$index];
            invariant(
                $kind === 'signal' || $message['value'] === $value,
                'Workflow delivery id already used with different contents',
            );
        }

        $position = $kind === 'signal' ? 0 : $index + 1;
        $due = false;
        $wake = false;
        $ready = $run->ready;
        foreach ($run->waits as $key => $target) {
            if (
                self::matches($target, $kind, $name, $position, $message['at'])
            ) {
                $due = true;
                if (!C\contains($ready, $key)) $wake = true;
                $ready[] = $key;
            }
        }
        if ($wake && $run->ready === keyset[])
            self::schedule($run, 'waiting', $now, $now);
        $run->ready = $ready;
        $run->messages[$stream] = $messages;
        $run->requests[$stream] = $requests;
        return shape(
            'status' => $due
                ? \Laravel\Workflow\WorkflowResumeStatus::DUE
                : \Laravel\Workflow\WorkflowResumeStatus::QUEUED,
            'run_id' => $id,
        );
    }

    public async function waiting(string $token): Awaitable<?string> {
        invariant($token !== '', 'A workflow token is required');
        $id = $this->owners[$token] ?? null;
        if ($id is null) return null;
        $run = $this->runs[$id];
        foreach ($run->waits as $key => $wait) {
            if (
                $wait['kind'] === 'token' &&
                $wait['name'] === $token &&
                !C\contains($run->ready, $key)
            ) return $id;
        }
        return null;
    }

    public async function owner(string $token): Awaitable<?string> {
        invariant($token !== '', 'A workflow token is required');
        return $this->owners[$token] ?? null;
    }

    public async function pending(
        string $route,
        int $limit,
    ): Awaitable<vec<\Laravel\Workflow\DriverDelivery>> {
        invariant($limit > 0, 'Invalid workflow delivery limit');
        $deliveries = vec[];
        foreach ($this->runs as $state) {
            $run = $state->run;
            if (!$state->pending || $run['route'] !== $route) continue;
            $deliveries[] = shape(
                'id' => $run['id'],
                'name' => $run['name'],
                'route' => $route,
                'generation' => $run['generation'],
                'physical' => $run['physical'],
                'at' => $run['at'] as nonnull,
            );
        }
        return Vec\take(
            Vec\sort(
                $deliveries,
                ($first, $second) ==> {
                    $order = $first['at'] <=> $second['at'];
                    return $order === 0
                        ? Str\compare($first['id'], $second['id'])
                        : $order;
                },
            ),
            $limit,
        );
    }

    public async function published(
        string $id,
        string $physical,
    ): Awaitable<void> {
        $run = $this->runs[$id] ?? null;
        if ($run is nonnull && $run->run['physical'] === $physical)
            $run->pending = false;
    }

    public async function recoverable(
        string $route,
        int $now,
        int $grace,
        int $limit,
        ?string $after = null,
    ): Awaitable<vec<\Laravel\Workflow\DriverRun>> {
        invariant(
            $limit > 0 && $grace >= 0,
            'Invalid workflow recovery bounds',
        );
        $runs = vec[];
        foreach ($this->runs as $id => $run) {
            if (
                $run->run['route'] === $route &&
                ($after is null || Str\compare($id, $after) > 0) &&
                self::canRecover($run, $now, $grace)
            )
                $runs[] = $run->run;
        }
        return Vec\take(
            Vec\sort(
                $runs,
                ($first, $second) ==> Str\compare($first['id'], $second['id']),
            ),
            $limit,
        );
    }

    public async function recover(
        string $id,
        string $physical,
    ): Awaitable<bool> {
        $now = $this->timestamp();
        $run = $this->runs[$id] ?? null;
        if (
            $run is null ||
            $run->run['physical'] !== $physical ||
            !self::canRecover($run, $now, 0)
        ) return false;
        self::schedule($run, $run->run['state'], $now, $now);
        return true;
    }

    public async function recent(
        int $limit,
        dict<string, string> $matching,
        ?string $state,
        ?string $name,
    ): Awaitable<vec<\Laravel\Workflow\DriverRun>> {
        invariant($limit > 0 && $limit <= 1000, 'Invalid workflow list limit');
        $runs = vec[];
        foreach ($this->runs as $workflow) {
            $run = $workflow->run;
            if (
                ($state is nonnull && $run['state'] !== $state) ||
                ($name is nonnull && $run['name'] !== $name)
            ) continue;
            if (self::attributesMatch($run, $matching)) $runs[] = $run;
        }
        return Vec\take(
            Vec\sort(
                $runs,
                ($first, $second) ==> {
                    $order = $second['updated_at'] <=> $first['updated_at'];
                    return $order === 0
                        ? Str\compare($second['id'], $first['id'])
                        : $order;
                },
            ),
            $limit,
        );
    }

    public async function prune(int $before): Awaitable<int> {
        invariant(
            $before <= $this->timestamp(),
            'Cutoff cannot be in the future',
        );
        $count = 0;
        foreach ($this->runs as $id => $state) {
            if (self::active($state) || $state->run['updated_at'] > $before)
                continue;
            $key = $state->key;
            if ($key is nonnull) unset($this->starts[$key]);
            unset($this->runs[$id]);
            unset($this->stepTraces[$id]);
            $this->retired[] = $id;
            $count++;
        }
        return $count;
    }

    private function checked(
        string $id,
        string $lease,
    ): \Laravel\Workflow\MemoryWorkflowState {
        $run = $this->runs[$id] ?? null;
        if ($run is nonnull && $run->run['state'] === 'cancelled')
            throw new \Laravel\Workflow\WorkflowCancelled();
        if ($run is null || !self::ownsLease($run, $lease, $this->timestamp()))
            throw
                new \Laravel\Workflow\WorkflowLeaseLost('Workflow lease lost');
        return $run;
    }

    private function close(
        \Laravel\Workflow\MemoryWorkflowState $run,
        string $state,
        ?string $output,
        ?string $error,
        int $now,
    ): \Laravel\Workflow\DriverRun {
        $id = $run->run['id'];
        $run->run['state'] = $state;
        $run->run['at'] = null;
        $run->run['updated_at'] = $now;
        $run->run['output'] = $output;
        $run->run['error'] = $error;
        $run->run['errors'] = $state === 'failed' ? $run->run['errors'] + 1 : 0;
        $run->lease = null;
        $run->until = 0;
        $run->pending = false;
        $run->waits = dict[];
        $run->ready = keyset[];
        $unique = $run->unique;
        if ($unique is nonnull && ($this->unique[$unique] ?? null) === $id)
            unset($this->unique[$unique]);
        foreach ($run->tokens as $token)
            unset($this->owners[$token]);
        $run->tokens = keyset[];
        $snapshot = $run->run;
        if ($run->purge) {
            $run->run['payload'] = null;
            $run->run['context'] = null;
            $run->run['output'] = null;
            $run->journal = dict[];
            $run->messages = dict[];
            $run->requests = dict[];
        } else if ($state !== 'failed') {
            foreach ($run->messages as $stream => $_) {
                if (Str\starts_with($stream, "token\0")) {
                    unset($run->messages[$stream]);
                    unset($run->requests[$stream]);
                }
            }
        }
        return $snapshot;
    }

    private static function schedule(
        \Laravel\Workflow\MemoryWorkflowState $run,
        string $state,
        int $at,
        int $now,
    ): void {
        $run->run['physical'] = self::newId();
        $run->run['state'] = $state;
        $run->run['at'] = $at;
        $run->run['updated_at'] = $now;
        $run->lease = null;
        $run->until = 0;
        $run->pending = true;
    }

    private function checkTokenOwner(string $id, string $token): void {
        invariant($token !== '', 'A workflow token is required');
        $owner = $this->owners[$token] ?? null;
        if ($owner is nonnull && $owner !== $id)
            throw new \Laravel\Workflow\WorkflowTokenOwned($owner);
    }

    private function own(
        \Laravel\Workflow\MemoryWorkflowState $run,
        string $token,
    ): void {
        $this->owners[$token] = $run->run['id'];
        $run->tokens[] = $token;
    }

    public function timestamp(): int {
        return $this->clock?->timestamp() ?? \time();
    }

    private static function expires(int $now, int $ttl): int {
        invariant(
            $ttl > 0 && $now <= \PHP_INT_MAX - $ttl,
            'Invalid workflow lease duration',
        );
        return $now + $ttl;
    }

    private static function ownsLease(
        \Laravel\Workflow\MemoryWorkflowState $state,
        string $lease,
        int $now,
    ): bool {
        return $state->lease === $lease && $state->until > $now;
    }

    private static function canRecover(
        \Laravel\Workflow\MemoryWorkflowState $state,
        int $now,
        int $grace,
    ): bool {
        return self::active($state) &&
            !$state->pending &&
            ($state->lease is null || $state->until <= $now) &&
            $now >= \PHP_INT_MIN + $grace &&
            self::recoveryAt($state->run) <= $now - $grace;
    }

    private static function recoveryAt(\Laravel\Workflow\DriverRun $run): int {
        return $run['at'] ?? $run['updated_at'];
    }

    private static function active(
        \Laravel\Workflow\MemoryWorkflowState $state,
    ): bool {
        return !self::terminal($state->run['state']);
    }

    private static function terminal(string $state): bool {
        return C\contains(keyset['completed', 'cancelled', 'failed'], $state);
    }

    private static function message(
        \Laravel\Workflow\MemoryWorkflowState $state,
        string $kind,
        string $name,
        int $position,
        ?int $deadline,
    ): ?\Laravel\Workflow\MemoryWorkflowMessage {
        $index = $kind === 'signal' ? $position : $position - 1;
        $message = $state->messages[self::stream($kind, $name)][$index] ?? null;
        if (
            $message is null ||
            ($deadline is nonnull && $message['at'] > $deadline)
        ) return null;
        return $message;
    }

    private static function matches(
        \Laravel\Workflow\WorkflowWait $target,
        string $kind,
        string $name,
        int $position,
        int $received,
    ): bool {
        $deadline = $target['deadline'] ?? null;
        return $target['kind'] === $kind &&
            $target['name'] === $name &&
            $target['position'] === $position &&
            ($deadline is null || $received <= $deadline);
    }

    private static function validatePosition(
        string $kind,
        int $position,
    ): void {
        invariant(
            ($kind === 'signal' && $position === 0) ||
                (($kind === 'inbox' || $kind === 'token') && $position > 0),
            'Invalid workflow message position',
        );
    }

    private static function validateAttribute(
        string $key,
        string $value,
    ): void {
        invariant(
            Regex\matches($key, re'/^[a-z0-9_.-]{1,80}$/D') &&
                Str\length($value) <= 255,
            'Invalid workflow attribute',
        );
    }

    private static function newId(): string {
        return SecureRandom\string(48, '0123456789abcdef');
    }

    private static function attributesMatch(
        \Laravel\Workflow\DriverRun $run,
        dict<string, string> $matching,
    ): bool {
        foreach ($matching as $key => $value) {
            if (($run['attributes'][$key] ?? null) !== $value) return false;
        }
        return true;
    }

    private static function pair(string $first, string $second): string {
        return (string)Str\length($first).':'.$first.$second;
    }

    private static function stream(string $kind, string $name): string {
        return $kind."\0".$name;
    }

    private static function waitKey(
        \Laravel\Workflow\WorkflowWait $wait,
    ): string {
        return (string)$wait['position'].
            "\0".
            self::stream($wait['kind'], $wait['name']);
    }

    private static function notFound(): \Laravel\Workflow\WorkflowTokenResume {
        return shape(
            'status' => \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
            'run_id' => null,
        );
    }
}
