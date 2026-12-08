namespace Hacklar;

use namespace HH\Lib\{C, Regex, SecureRandom, Str, Vec};
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{WorkerEvent, WorkerOptions};
enum ImmediateQueue: string {
    SYNC = 'sync';
    DISCARD = 'discard';
}

type JobHandler = (function(string): Awaitable<void>);
type QueueEntry = shape('name' => string, 'payload' => string, ?'delay' => int);
type QueueDispatch = shape(
    'id' => string,
    'name' => string,
    'payload' => string,
    'available_at' => int,
    'delay' => int,
    'connection' => string,
    'queue' => string,
    ?'chain' => vec<\Hacklar\GroupEntry>,
    ?'on_complete' => ?\Hacklar\GroupEntry,
    ?'group_options' => \Hacklar\JobGroupOptions,
);
type QueueInterceptor = (function(\Hacklar\QueueDispatch): ?(function(): void));
type QueueGroupDispatch = shape(
    'id' => string,
    'mode' => \Hacklar\JobGroupMode,
    'entries' => vec<\Hacklar\GroupEntry>,
    'on_complete' => ?\Hacklar\GroupEntry,
    'available_at' => int,
    'delay' => int,
    'connection' => string,
    'queue' => string,
    'options' => \Hacklar\JobGroupOptions,
);
type QueueGroupInterceptor = (function(
    \Hacklar\QueueGroupDispatch,
): ?(function(): void));
type QueuePlanDispatch = shape(
    'id' => string,
    'plan' => \Hacklar\JobGroupPlan,
    'connection' => string,
    'queue' => string,
);
type QueuePlanInterceptor = (function(
    \Hacklar\QueuePlanDispatch,
): ?(function(): void));
type WorkflowStartDispatch = shape(
    'id' => string,
    'name' => string,
    'payload' => string,
    'available_at' => int,
    'connection' => string,
    'queue' => string,
    'key' => ?string,
    'unique' => ?string,
    'attributes' => dict<string, string>,
    'purge' => bool,
    'context' => ?string,
    'tokens' => vec<string>,
);
type WorkflowStartInterceptor = (function(
    \Hacklar\WorkflowStartDispatch,
): ?(function(): void));
type JobMiddleware = (function(string, \Hacklar\JobHandler): Awaitable<void>);
type JobLifecycle = shape(
    'phase' => string,
    'id' => string,
    'name' => string,
    'queue' => string,
    'connection' => string,
    'attempt' => int,
    ?'exception' => string,
);
type WorkflowFailureHandler = (function(
    \Laravel\Workflow\WorkflowFailed,
    string,
): Awaitable<void>);
final class ReleaseJob extends \Exception {
    public function __construct(public int $delay) {
        invariant($delay >= 0, 'Invalid release delay');
        parent::__construct('Release job');
    }
}

enum JobDisposition: string {
    COMPLETED = 'completed';
    SKIPPED = 'skipped';
    SUSPENDED = 'suspended';
    POSTPONED = 'postponed';
    FAILED = 'failed';
}

type JobDecision = shape(
    'disposition' => \Hacklar\JobDisposition,
    'at' => ?int,
    'failure' => ?\Throwable,
    ?'backoff' => int,
    ?'timeout_ms' => int,
);
type JobResume = shape('at' => int, 'suspended' => bool);

final class JobQueue {
    const string GROUP_JOB = 'lara.group';
    const string DEBOUNCE_JOB = 'lara.debounced';
    const string WORKFLOW_RETRY_JOB = 'lara.workflow.retry';
    const string WORKFLOW_WAKE_JOB = 'lara.workflow.wake';
    const string WORKFLOW_STORE_PREFIX = 'lara.workflow.store.';

    private ?Dispatcher<WorkerEvent> $deliveryEvents = null;
    private dict<string, (function(string): Awaitable<void>)> $handlers =
        dict[];
    private dict<string, (function(
        \Illuminate\Log\Context\Repository,
        string,
    ): Awaitable<void>)> $contextual = dict[];
    private dict<string, \Hacklar\ManagedJobHandler> $managed = dict[];
    private keyset<string> $typed = keyset[];
    private dict<string, (function(string): \Hacklar\JobOptions)> $policies =
        dict[];
    private dict<string, \Hacklar\JobFailedHandler> $onFailed = dict[];
    private dict<string, \Hacklar\WorkflowFailureHandler> $onWorkflowFailed =
        dict[];
    private \Laravel\Workflow\WorkflowEvents $workflowEvents;
    private \Illuminate\Database\Connection $workflowDb;
    private ?string $workflowStoreJob = null;
    private ?\Laravel\Workflow\WorkflowDriver $workflowDriver = null;
    private ?\Hacklar\WorkflowStartInterceptor $workflowStartInterceptor = null;
    private ?\Hacklar\QueueInterceptor $interceptor = null;
    private ?\Hacklar\QueueGroupInterceptor $groupInterceptor = null;
    private ?\Hacklar\QueuePlanInterceptor $planInterceptor = null;
    private string $route;
    private string $sqlPartition;
    private string $connection;
    private dict<string, (function(
        \Laravel\Workflow\Workflow,
        string,
    ): Awaitable<?string>)> $flows = dict[];
    public function __construct(
        private \Illuminate\Database\Connection $db,
        private ?\Hacklar\QueueTransport $transport = null,
        private ?\Illuminate\Log\Logger $logger = null,
        private ?\Hacklar\ImmediateQueue $immediate = null,
        private string $queue = 'default',
        ?string $connection = null,
        private ?\Hacklar\QueueConnections $connections = null,
        private bool $shortPoll = false,
    ) {
        self::validateQueue($queue);
        $this->workflowEvents = new \Laravel\Workflow\WorkflowEvents($logger);
        $this->workflowDb = $db;
        $this->connection = $connection ??
            (
                $immediate is nonnull
                    ? (string)$immediate
                    : self::transportName($transport)
            );
        // The built-in SQL connection keeps its lane keys. The prefix is outside
        // the valid lane alphabet, so older workers cannot claim named SQL jobs.
        $this->sqlPartition = $transport is null &&
            $immediate is null &&
            $this->connection !== 'database'
            ? ':'.(\hash('sha256', $this->connection.':'.$queue) as string)
            : $queue;
        $route = $transport is null
            ? 'database:'.$this->sqlPartition
            : $transport->outbox()->route();
        $this->route = \hash('sha256', $route) as string;
        $this->register(
            self::DEBOUNCE_JOB,
            $payload ==> $this->runDebounced($payload),
        );
    }

    private static function transportName(
        ?\Hacklar\QueueTransport $transport,
    ): string {
        if ($transport is null) return 'database';
        if ($transport is \Illuminate\Queue\RedisQueue) return 'redis';
        if ($transport is \Illuminate\Queue\SqsQueue) return 'sqs';
        return \get_class($transport);
    }
    public static function validateQueue(string $name): void {
        \Illuminate\Queue\QueueManager::validateQueueName($name);
    }

    private function partition(): \Hacklar\Sql {
        return \Hacklar\Sql::compare(
            'queue_name',
            \Hacklar\Comparison::EQ,
            $this->sqlPartition,
        );
    }

    private function legacyDefaultLane(): bool {
        if ($this->queue !== 'default') return false;
        $transport = $this->transport;
        if ($transport is \Illuminate\Queue\RedisQueue)
            return $this->connection === 'redis';
        if ($transport is \Illuminate\Queue\SqsQueue)
            return $this->connection === 'sqs' || $this->connection === 'cloud';
        return $this->sqlPartition === 'default';
    }

    public function groupConnection(): string {
        return $this->connection;
    }

    public function groupLane(): string {
        return $this->queue;
    }

    public function groupRoute(): string {
        // Stored group routes already include the connection name. Keep
        // their logical lane stable independently of the physical partition.
        $transport = $this->transport;
        if ($transport is \Illuminate\Queue\RedisQueue)
            $route = \hash('sha256', $transport->legacyOutboxRoute()) as string;
        else if ($transport is null)
            $route = \hash('sha256', 'database:'.$this->queue) as string;
        else $route = $this->route;
        return \hash('sha256', $route.':'.$this->connection) as string;
    }

    public function forGroupRoute(
        string $connection,
        ?string $lane,
    ): \Hacklar\JobQueue {
        $catalog = $this->connections;
        if ($catalog is null) {
            invariant(
                $connection === $this->connection,
                'A queue catalog is required to select connection %s',
                $connection,
            );
            $lane ??= $this->queue;
            if ($lane === $this->queue) return $this;
            invariant(
                $this->immediate is null && $this->transport is null,
                'A queue catalog is required to select another lane',
            );
            $target = new \Hacklar\JobQueue(
                $this->db,
                null,
                $this->logger,
                null,
                $lane,
                $connection,
            );
        } else {
            list($connection, $lane) = $catalog->select($connection, $lane);
            if ($connection === $this->connection && $lane === $this->queue)
                return $this;
            invariant(
                $this->immediate is null &&
                    \Hacklar\ImmediateQueue::coerce($connection) is null,
                'Groups cannot switch to or from a synchronous or discard connection',
            );
            $target = $catalog->open(
                $this->db,
                $connection,
                $lane,
                $this->logger,
                $this->shortPoll,
            );
        }

        $target->handlers = $this->handlers;
        $target->handlers[self::DEBOUNCE_JOB] = (string $payload) ==>
            $target->runDebounced($payload);
        $target->contextual = $this->contextual;
        $target->managed = $this->managed;
        $target->typed = $this->typed;
        $target->policies = $this->policies;
        $target->onFailed = $this->onFailed;
        $target->flows = $this->flows;
        $target->onWorkflowFailed = $this->onWorkflowFailed;
        $target->workflowEvents = $this->workflowEvents;
        $target->workflowDb = $this->workflowDb;
        $target->workflowStoreJob = $this->workflowStoreJob;
        $target->workflowDriver = $this->workflowDriver;
        $target->workflowStartInterceptor = $this->workflowStartInterceptor;
        $target->interceptor = $this->interceptor;
        $target->groupInterceptor = $this->groupInterceptor;
        $target->planInterceptor = $this->planInterceptor;
        $target->observers = $this->observers;
        $target->deliveryEvents = $this->deliveryEvents;
        return $target;
    }

    public function withDeliveryEvents(Dispatcher<WorkerEvent> $events): this {
        $this->deliveryEvents = $events;
        return $this;
    }

    public function groupJobLane(string $name, string $payload): ?string {
        return $this->policy($name, $payload)->queue;
    }

    public function requiresDirectWorkflowDispatch(string $name): bool {
        return $this->workflowDriver is nonnull &&
            C\contains_key($this->flows, $name);
    }

    public function groups(): \Hacklar\JobGroups {
        return new \Hacklar\JobGroups(
            $this->db,
            $this,
            $this->immediate === \Hacklar\ImmediateQueue::DISCARD,
            $this->immediate is null ? $this->groupRoute() : null,
        );
    }
    private vec<(function(\Hacklar\JobLifecycle): void)> $observers = vec[];
    public function observe(
        (function(\Hacklar\JobLifecycle): void) $observer,
    ): void {
        $this->observers[] = $observer;
    }
    private function emit(
        string $phase,
        string $id,
        string $name,
        string $connection,
        int $attempt,
        ?\Throwable $failure = null,
    ): void {
        $event = shape(
            'phase' => $phase,
            'id' => $id,
            'name' => $name,
            'queue' => $this->queue,
            'connection' => $connection,
            'attempt' => $attempt,
        );
        if ($failure is nonnull) $event['exception'] = \get_class($failure);
        foreach ($this->observers as $observer) {
            try {
                $observer($event);
            } catch (\Throwable $error) {
                $this->logger?->log(
                    \Hacklar\LogLevel::ERROR,
                    'Job observer failed',
                    dict['exception' => \get_class($error)],
                );
            }
        }
    }
    public function register(
        string $name,
        \Hacklar\JobHandler $handler,
        vec<\Hacklar\JobMiddleware> $middleware = vec[],
        \Hacklar\JobOptions $options = shape(),
    ): void {
        invariant(!$this->registered($name), 'Duplicate job handler');
        foreach (\HH\Lib\Vec\reverse($middleware) as $wrap) {
            $next = $handler;
            $handler = (string $payload) ==> $wrap($payload, $next);
        }
        $this->handlers[$name] = $handler;
        if ($options !== shape()) $this->policies[$name] = $_ ==> $options;
    }
    public function manage(
        string $name,
        \Hacklar\ManagedJobHandler $handler,
        (function(string): \Hacklar\JobOptions) $policy,
        ?\Hacklar\JobFailedHandler $failed = null,
        vec<\Hacklar\JobAttemptMiddleware> $middleware = vec[],
    ): void {
        invariant(!$this->registered($name), 'Duplicate job handler');
        foreach (\HH\Lib\Vec\reverse($middleware) as $wrap) {
            $next = $handler;
            $handler = (\Hacklar\JobAttempt $attempt, string $payload) ==>
                $wrap($attempt, $payload, $next);
        }
        $this->managed[$name] = $handler;
        $this->policies[$name] = $policy;
        if ($failed is nonnull) $this->onFailed[$name] = $failed;
    }

    public function manageTyped<T as nonnull>(
        \Hacklar\TypedJob<T> $job,
        \Hacklar\TypedJobHandler<T> $handler,
        ?(function(string): \Hacklar\JobOptions) $policy = null,
        ?\Hacklar\TypedJobFailed<T> $failed = null,
        vec<\Hacklar\TypedJobMiddleware<T>> $middleware = vec[],
    ): void {
        foreach (\HH\Lib\Vec\reverse($middleware) as $wrap) {
            $next = $handler;
            $handler = (\Hacklar\JobAttempt $attempt, T $input) ==>
                $wrap($attempt, $input, $next);
        }
        $this->manage(
            $job->name,
            async ($attempt, $wire) ==> {
                $input = await $job->input
                    ->hydrate($attempt->transaction ?? $this->db, $wire);
                $attempt->check();
                await $handler($attempt, $input);
            },
            $policy ?? ($_ ==> shape()),
            $failed is null
                ? null
                : async (
                    \Hacklar\JobAttempt $attempt,
                    string $wire,
                    \Throwable $failure,
                ) ==> {
                    try {
                        $input = await $job->input
                            ->hydrate(
                                $attempt->transaction ?? $this->db,
                                $wire,
                            );
                    } catch (\Hacklar\JobModelMissing $_) {
                        return;
                    } catch (\Hacklar\InvalidJobPayload $_) {
                        return;
                    }
                    await $failed($attempt, $input, $failure);
                },
        );
        $this->typed[] = $job->name;
    }

    private function policy(
        string $name,
        string $payload,
        ?WorkerOptions $worker = null,
    ): \Hacklar\JobPolicy {
        $options = $this->policies[$name] ?? null;
        return new \Hacklar\JobPolicy(
            $options is null ? shape() : $options($payload),
            $worker,
        );
    }

    private async function policyForDelivery(
        \Hacklar\Executor $db,
        string $delivery,
        string $name,
        string $payload,
        ?WorkerOptions $worker = null,
    ): Awaitable<(\Hacklar\JobPolicy, ?\Hacklar\GroupMember)> {
        $member = null;
        if ($name === self::GROUP_JOB)
            $member = await $this->groups()
                ->resolveMember($db, $payload, $delivery);
        $policy = $this->policy(
            $member['name'] ?? $name,
            $member['payload'] ?? $payload,
            $worker,
        );
        return tuple($policy, $member);
    }

    private function attemptFor(
        string $id,
        string $name,
        int $number,
        ?\Hacklar\GroupMember $member = null,
        bool $standalone = false,
    ): \Hacklar\JobAttempt {
        $callback = $member['graph_callback'] ?? false;
        return new \Hacklar\JobAttempt(
            $id,
            $name,
            $this->queue,
            $number,
            $this->connection,
            null,
            $callback ? null : ($member['batch_id'] ?? null),
            $callback ? null : ($member['chain_id'] ?? null),
            $standalone &&
                $member is null &&
                C\contains_key($this->managed, $name),
        );
    }

    private function jobContext(
        string $name,
        string $payload,
    ): ?(\Illuminate\Log\Context\Repository, string) {
        return C\contains_key($this->contextual, $name)
            ? \Illuminate\Log\Context\Repository::decode($payload)
            : null;
    }

    private async function executeAttempt(
        \Hacklar\JobAttempt $attempt,
        string $payload,
        ?(\Illuminate\Log\Context\Repository, string) $context,
    ): Awaitable<void> {
        $name = $attempt->name;
        $managed = $this->managed[$name] ?? null;
        if ($context is nonnull) {
            list($work, $contents) = $context;
            await $this->contextual[$name]($work, $contents);
        } else if ($managed is nonnull) {
            await $managed($attempt, $payload);
        } else await $this->handlers[$name]($payload);
        $attempt->check();
    }

    public async function attempt(
        string $name,
        string $payload,
        int $number = 1,
    ): Awaitable<\Hacklar\JobAttemptResult> {
        invariant(
            $number > 0 &&
                $name !== self::GROUP_JOB &&
                !$this->isWorkflow($name),
            'Expected a job and positive attempt number',
        );
        $attempt = $this->attemptFor($this->newId($name), $name, $number);
        $policy = null;
        try {
            $policy = $this->policy($name, $payload);
            $attempt->begin($policy->timeoutMs ?? 60000);
            await $this->executeAttempt(
                $attempt,
                $payload,
                $this->jobContext($name, $payload),
            );
            return shape('status' => \Hacklar\JobAttemptStatus::SUCCEEDED);
        } catch (\Hacklar\ReleaseJob $released) {
            return shape(
                'status' => \Hacklar\JobAttemptStatus::RELEASED,
                'delay' => $released->delay,
            );
        } catch (\Hacklar\DeleteJob $_) {
            return shape('status' => \Hacklar\JobAttemptStatus::DELETED);
        } catch (\Hacklar\JobModelMissing $failure) {
            return ($policy?->failWhenMissingModels ?? true)
                ? shape(
                    'status' => \Hacklar\JobAttemptStatus::FAILED,
                    'failure' => $failure,
                )
                : shape('status' => \Hacklar\JobAttemptStatus::DELETED);
        } catch (\Throwable $failure) {
            return shape(
                'status' => \Hacklar\JobAttemptStatus::FAILED,
                'failure' => $failure,
            );
        }
    }

    public async function dispatchSync(
        string $name,
        string $payload,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<void> {
        invariant(
            $name !== self::GROUP_JOB && !$this->isWorkflow($name),
            'Expected a registered job',
        );
        $id = $this->newId($name);
        $connection = (string)\Hacklar\ImmediateQueue::SYNC;
        if (
            $this->intercepted(
                null,
                $id,
                $name,
                $payload,
                \time(),
                0,
                $connection,
            )
        )
            return;
        $attempt = new \Hacklar\JobAttempt(
            $id,
            $name,
            $this->queue,
            1,
            $connection,
            $tx,
            null,
            null,
            C\contains_key($this->managed, $name),
        );
        $policy = null;
        $delivery = $this->synchronousDelivery($id, $name, 1);
        if ($delivery is nonnull) await $delivery->processing();
        try {
            $policy = $this->policy($name, $payload);
            $attempt->begin($policy->timeoutMs ?? 60000);
            $run = () ==> $this->run(
                $id,
                $name,
                $payload,
                true,
                $attempt,
                $finished ==> $this->dispatchContinuation($finished, $tx),
            );
            await ($delivery is null ? $run() : $delivery->measure($run));
        } catch (\Throwable $failure) {
            if (!$this->settleMissingInline($attempt, $policy, $failure)) {
                if ($delivery is nonnull)
                    await $delivery->exceptionOccurred($failure);
                await $this->reportFailure($attempt, $payload, $failure);
                if ($delivery is nonnull) await $delivery->failed($failure);
                throw $failure;
            }
        } finally {
            if ($delivery is nonnull) await $delivery->completeSynchronous();
        }
    }

    private function synchronousDelivery(
        string $id,
        string $name,
        int $attempts,
    ): ?JobDeliveryEvents {
        $events = $this->deliveryEvents;
        return $events is null
            ? null
            : JobDeliveryEvents::synchronous(
                $events,
                $this->queue,
                $id,
                $name,
                $attempts,
            );
    }

    public function contextual(
        string $name,
        (function(
            \Illuminate\Log\Context\Repository,
            string,
        ): Awaitable<void>) $handle,
    ): void {
        invariant(!$this->registered($name), 'Duplicate job handler');
        $this->contextual[$name] = $handle;
    }
    public function pushContext(
        \Illuminate\Log\Context\Repository $context,
        string $name,
        string $payload,
        int $delay = 0,
    ): Awaitable<string> {
        invariant(
            C\contains_key($this->contextual, $name),
            'Expected a contextual job handler',
        );
        return $this->push($name, $context->encode($payload), $delay);
    }
    public function workflow(
        string $name,
        (function(
            \Laravel\Workflow\Workflow,
            string,
        ): Awaitable<void>) $handler,
    ): void {
        $this->workflowResult($name, async ($flow, $payload) ==> {
            await $handler($flow, $payload);
            return null;
        });
    }
    public function workflowResult(
        string $name,
        (function(
            \Laravel\Workflow\Workflow,
            string,
        ): Awaitable<?string>) $handler,
        ?\Hacklar\WorkflowFailureHandler $failed = null,
    ): void {
        invariant(!$this->registered($name), 'Duplicate workflow');
        $this->flows[$name] = $handler;
        if ($failed is nonnull) $this->onWorkflowFailed($name, $failed);
    }

    public function onWorkflowFailed(
        string $name,
        \Hacklar\WorkflowFailureHandler $failed,
    ): void {
        invariant(
            $name !== self::GROUP_JOB &&
                C\contains_key($this->flows, $name) &&
                !C\contains_key($this->onWorkflowFailed, $name),
            'Expected a registered workflow without a failure hook',
        );
        $this->onWorkflowFailed[$name] = $failed;
    }

    public function withWorkflowEvents(
        \Laravel\Workflow\WorkflowEvents $events,
    ): this {
        $this->workflowEvents = $events;
        return $this;
    }

    public function withWorkflowStore(
        \Illuminate\Database\Connection $db,
        string $name,
    ): this {
        \Illuminate\Queue\QueueManager::validateName($name);
        $sameConnection = \spl_object_hash($db) === \spl_object_hash($this->db);
        invariant(
            $sameConnection === ($name === 'database'),
            'A separate workflow database requires its own store name',
        );
        $this->workflowDb = $db;
        $this->workflowDriver = null;
        $this->workflowStoreJob = $name === 'database'
            ? null
            : self::WORKFLOW_STORE_PREFIX.(\hash('sha256', $name) as string);
        return $this;
    }

    public function withWorkflowDriver(
        \Laravel\Workflow\WorkflowDriver $driver,
        string $name,
    ): this {
        \Illuminate\Queue\QueueManager::validateName($name);
        invariant(
            $name !== 'database',
            'A workflow driver requires its own store name',
        );
        invariant(
            $this->immediate is null,
            'Workflow drivers require a worker queue',
        );
        $this->workflowDriver = $driver;
        $this->workflowDb = $this->db;
        $this->workflowStoreJob = self::WORKFLOW_STORE_PREFIX.
            (\hash('sha256', "driver\0".$name) as string);
        return $this;
    }

    public function workflowDatabase(): \Illuminate\Database\Connection {
        return $this->workflowDb;
    }

    private function workflowRoute(): string {
        return $this->workflowStoreJob is null
            ? $this->route
            : (
                \hash('sha256', $this->workflowStoreJob.':'.$this->route)
                    as string
            );
    }

    private function requireWorkflowTransaction(
        \Hacklar\Executor $scope,
    ): void {
        if ($this->workflowStoreJob is nonnull)
            invariant(
                $scope is \Hacklar\Transaction &&
                    $this->workflowDb->owns($scope),
                'Expected a transaction on the configured workflow database',
            );
    }

    public function pruneWorkflows(int $before): Awaitable<int> {
        $driver = $this->workflowDriver;
        if ($driver is nonnull) return $driver->prune($before);
        return \Laravel\Workflow\WorkflowRuns::prune(
            $this->workflowDb,
            $before,
            $this->workflowStoreJob is nonnull,
        );
    }

    public function workflowEvents(): \Laravel\Workflow\WorkflowEvents {
        return $this->workflowEvents;
    }

    public async function inspectWorkflow(
        string $id,
    ): Awaitable<?\HackCompat\RawRow> {
        $driver = $this->workflowDriver;
        if ($driver is null)
            return await \Laravel\Workflow\WorkflowRuns::show(
                $this->workflowDb,
                $id,
            );
        $run = await $driver->find($id);
        return $run is null ? null : self::driverRunRow($run);
    }

    public async function advanceWorkflow(string $id): Awaitable<bool> {
        $driver = $this->workflowDriver;
        invariant(
            $driver is nonnull,
            'Direct advances require a workflow driver',
        );
        $run = await $driver->find($id);
        if ($run is null || $run['route'] !== $this->workflowRoute())
            return false;
        $claim = await $driver->claim(
            $id,
            $run['physical'],
            $run['generation'],
            \Laravel\Workflow\WorkflowLease::DEFAULT_SECONDS,
        );
        if ($claim['status'] !== \Laravel\Workflow\DriverClaimStatus::CLAIMED)
            return false;
        await $this->runClaimedDriverWorkflow(
            $driver,
            $claim['run'] as nonnull,
            $claim['lease'] as nonnull,
            null,
        );
        return true;
    }

    public async function workflowExists(string $id): Awaitable<bool> {
        $driver = $this->workflowDriver;
        $run = await (
            $driver is null
                ? \Laravel\Workflow\WorkflowRuns::find(
                    $this->workflowDatabase(),
                    $id,
                )
                : $driver->find($id)
        );
        return $run is nonnull;
    }

    public async function recentWorkflows(
        int $limit,
        dict<string, string> $matching,
        ?string $state,
        ?string $name,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        $driver = $this->workflowDriver;
        if ($driver is null)
            return await \Laravel\Workflow\WorkflowRuns::recent(
                $this->workflowDb,
                $limit,
                $matching,
                $state,
                $name,
            );
        return Vec\map(
            await $driver->recent($limit, $matching, $state, $name),
            $run ==> self::driverRunRow($run, false),
        );
    }

    public function workflowTokenOwner(string $token): Awaitable<?string> {
        $driver = $this->workflowDriver;
        return $driver is null
            ? \Laravel\Workflow\WorkflowTokens::owner($this->workflowDb, $token)
            : $driver->owner($token);
    }

    public async function signalWorkflow(
        string $id,
        string $name,
        string $value,
    ): Awaitable<void> {
        $driver = $this->workflowDriver;
        if ($driver is null) {
            await (
                new \Laravel\Workflow\Workflow($this->workflowDb, $id, true)
            )->signal($name, $value);
            return;
        }
        await $this->deliverDriverWorkflow(
            $driver,
            'signal',
            $id,
            $name,
            $value,
            null,
        );
    }

    public async function deliverWorkflow(
        string $id,
        string $inbox,
        string $requestKey,
        string $value,
    ): Awaitable<void> {
        $driver = $this->workflowDriver;
        if ($driver is null) {
            await (new \Laravel\Workflow\Workflow($this->workflowDb, $id))
                ->inbox($inbox)
                ->deliver($requestKey, $value);
            return;
        }
        await $this->deliverDriverWorkflow(
            $driver,
            'inbox',
            $id,
            $inbox,
            $value,
            $requestKey,
        );
    }

    private async function deliverDriverWorkflow(
        \Laravel\Workflow\WorkflowDriver $driver,
        string $kind,
        string $id,
        string $name,
        string $value,
        ?string $key,
    ): Awaitable<void> {
        $result = await $driver->deliver($kind, $name, $value, $id, $key);
        if (
            $result['status'] !==
                \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND
        )
            return;
        $run = await $driver->find($id);
        if ($run is null)
            throw new \Hacklar\HttpError(404, 'Workflow not found');
        if ($run['state'] === 'cancelled')
            throw new \Laravel\Workflow\WorkflowCancelled();
        throw new \Hacklar\HttpError(409, 'Workflow is closed');
    }

    private static function driverRunRow(
        \Laravel\Workflow\DriverRun $run,
        bool $details = true,
    ): \HackCompat\RawRow {
        $row = dict[
            'id' => $run['id'],
            'name' => $run['name'],
            'state' => $run['state'],
            'resume_at' => $run['at'],
            'retry_count' => $run['generation'],
            'updated_at' => $run['updated_at'],
            'last_error' => $run['error'],
        ];
        if (!$details) return $row;
        $row['attributes'] = $run['attributes'];
        $row['purged'] = $run['payload'] is null;
        $row['waits'] = Vec\map(
            $run['waits'] ?? vec[],
            $wait ==> {
                $item = dict[
                    'kind' => $wait['kind'],
                    'position_no' => $wait['position'],
                    'deadline' => $wait['deadline'] ?? null,
                ];
                $name = $wait['name'];
                if (\preg_match('//u', $name) === 1) $item['name'] = $name;
                else $item['name_base64'] = \base64_encode($name);
                return $item;
            },
        );
        foreach (
            dict['input' => $run['payload'], 'output' => $run['output']] as
                $key => $value
        ) {
            if ($value is null) continue;
            if (\preg_match('//u', $value) === 1) $row[$key] = $value;
            else $row[$key.'_base64'] = \base64_encode($value);
        }
        return $row;
    }

    public function cancelWorkflow(
        string $id,
        ?string $reason = null,
    ): Awaitable<bool> {
        $driver = $this->workflowDriver;
        if ($driver is nonnull)
            return $this->cancelDriverWorkflow($driver, $id, $reason);
        return \Laravel\Workflow\WorkflowRuns::cancel(
            $this->workflowDb,
            $this->workflowEvents,
            $id,
            $reason,
            $this->workflowStoreJob is nonnull,
        );
    }

    private async function cancelDriverWorkflow(
        \Laravel\Workflow\WorkflowDriver $driver,
        string $id,
        ?string $reason,
    ): Awaitable<bool> {
        $run = await $driver->cancel($id, $reason);
        if ($run is null) return false;
        await $this->workflowEvents
            ->publishCancelled(self::driverRunInfo($run), $reason);
        return true;
    }

    private static function driverRunInfo(
        \Laravel\Workflow\DriverRun $run,
    ): \Laravel\Workflow\WorkflowRunInfo {
        $context = $run['context'];
        return new \Laravel\Workflow\WorkflowRunInfo(
            $run['id'],
            $run['name'],
            $run['generation'],
            $context is null
                ? new \Illuminate\Log\Context\Repository()
                : \Illuminate\Log\Context\Repository::decode($context)[0],
        );
    }

    public function resumeWorkflow(
        string $token,
        string $value,
        ?string $requestKey = null,
        ?string $expectedOwner = null,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<\Laravel\Workflow\WorkflowTokenResume> {
        $driver = $this->workflowDriver;
        if ($driver is nonnull) {
            invariant(
                $tx is null,
                'A non-SQL workflow driver owns its transaction',
            );
            return $driver->deliver(
                'token',
                $token,
                $value,
                null,
                $requestKey,
                $expectedOwner,
            );
        }
        if ($tx is nonnull) $this->requireWorkflowTransaction($tx);
        return \Laravel\Workflow\WorkflowTokens::resume(
            $this->workflowDb,
            $token,
            $value,
            $requestKey,
            $expectedOwner,
            $tx,
        );
    }

    public function waitingWorkflow(string $token): Awaitable<?string> {
        $driver = $this->workflowDriver;
        if ($driver is nonnull) return $driver->waiting($token);
        return \Laravel\Workflow\WorkflowTokens::waiting(
            $this->workflowDb,
            $token,
        );
    }

    public async function push(
        string $name,
        string $payload,
        int $delay = 0,
    ): Awaitable<string> {
        $transport = $this->transport;
        $at = \time() + $delay;
        if (
            $transport is null ||
            $name === self::GROUP_JOB ||
            C\contains_key($this->flows, $name)
        )
            return await $this->enqueueDispatch(
                $this->db,
                $name,
                $payload,
                $at,
                $delay,
            );
        $id = $this->newId($name);
        if ($this->intercepted(null, $id, $name, $payload, $at, $delay))
            return $id;
        $events = $this->enqueueEvents(vec[shape(
            'id' => $id,
            'name' => $name,
            'payload' => $payload,
            'at' => $at,
            'queued_at' => $at - $delay,
        )]);
        if ($events is nonnull) await $events->queueing();
        await $transport->publish($id, $name, $payload, $at);
        if ($events is nonnull) await $events->queued();
        return $id;
    }

    public async function bulk(
        vec<\Hacklar\QueueEntry> $entries,
    ): Awaitable<void> {
        if ($this->workflowStoreJob is null) {
            await $this->pushMany($entries);
            return;
        }
        // Separate workflow stores cannot share one batch with ordinary jobs.
        $batch = vec[];
        $isWorkflow = false;
        foreach ($entries as $entry) {
            $nextIsWorkflow = C\contains_key($this->flows, $entry['name']);
            if ($batch !== vec[] && $isWorkflow !== $nextIsWorkflow) {
                await $this->pushMany($batch);
                $batch = vec[];
            }
            $batch[] = $entry;
            $isWorkflow = $nextIsWorkflow;
        }
        if ($batch !== vec[]) await $this->pushMany($batch);
    }

    public async function pushMany(
        vec<\Hacklar\QueueEntry> $entries,
    ): Awaitable<vec<string>> {
        if (
            $this->workflowDriver is nonnull &&
            C\any(
                $entries,
                $entry ==> C\contains_key($this->flows, $entry['name']),
            )
        ) {
            invariant(
                !C\any(
                    $entries,
                    $entry ==> !C\contains_key($this->flows, $entry['name']),
                ),
                'Queue jobs and workflow-driver starts need separate batches',
            );
            $ids = vec[];
            foreach ($entries as $entry)
                $ids[] = await $this->push(
                    $entry['name'],
                    $entry['payload'],
                    $entry['delay'] ?? 0,
                );
            return $ids;
        }
        $transport = $this->transport;
        if ($transport is nonnull && !$this->includesWorkflow($entries)) {
            $messages = $this->messages($entries);
            $live = $this->liveMessages(null, $messages);
            if ($live !== vec[]) {
                $events = $this->enqueueEvents($live);
                if ($events is nonnull) await $events->queueing();
                try {
                    await $transport->publishMany($live);
                } catch (QueueBatchFailure $failure) {
                    if ($events is nonnull)
                        await $events->accepted(keyset($failure->accepted));
                    throw $failure;
                }
                if ($events is nonnull) await $events->queued();
            }
            return \HH\Lib\Vec\map($messages, $message ==> $message['id']);
        }
        $db = $this->batchDatabase($entries);
        return await $db->transaction(
            $tx ==> $this->enqueueMany($tx, $entries),
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    public async function enqueueMany(
        \Hacklar\Transaction $tx,
        vec<\Hacklar\QueueEntry> $entries,
    ): Awaitable<vec<string>> {
        if ($this->workflowDriver is nonnull)
            invariant(
                !C\any(
                    $entries,
                    $entry ==> C\contains_key($this->flows, $entry['name']),
                ),
                'A non-SQL workflow driver owns its transaction',
            );
        $db = $this->batchDatabase($entries);
        if ($this->workflowStoreJob is nonnull)
            invariant(
                $db->owns($tx),
                'The batch transaction belongs to another database',
            );
        $messages = $this->messages($entries);
        if ($this->immediate is nonnull || $this->includesWorkflow($entries)) {
            $ids = vec[];
            foreach ($messages as $message) {
                $name = $message['name'];
                if (C\contains_key($this->flows, $name))
                    $ids[] = await $this->enqueueWorkflow(
                        $tx,
                        $name,
                        $message['payload'],
                        $message['at'],
                        null,
                    );
                else if ($this->interceptMessage($tx, $message))
                    $ids[] = $message['id'];
                else
                    $ids[] = await $this->storeDispatch(
                        $tx,
                        $message['id'],
                        $name,
                        $message['payload'],
                        $message['at'],
                        $message['at'] -
                            ($message['queued_at'] ?? $message['at']),
                    );
            }
            return $ids;
        }
        $live = $this->liveMessages($tx, $messages);
        if ($live !== vec[]) {
            $events = $this->enqueueEvents($live);
            if ($events is nonnull) await $events->queueing();
            $transport = $this->transport;
            if ($transport is nonnull)
                await $transport->outbox()->putMany($tx, $live);
            else await $this->insertJobs($tx, $live);
            if ($events is nonnull) await $events->queued($tx);
        }
        return \HH\Lib\Vec\map($messages, $message ==> $message['id']);
    }

    public function intercept(
        \Hacklar\QueueInterceptor $interceptor,
        ?\Hacklar\QueueGroupInterceptor $groups,
        ?\Hacklar\QueuePlanInterceptor $plans = null,
    ): void {
        invariant(
            $this->interceptor is null,
            'Queue already has a dispatch interceptor',
        );
        $this->interceptor = $interceptor;
        $this->groupInterceptor = $groups;
        $this->planInterceptor = $plans;
    }

    public function interceptWorkflowStarts(
        \Hacklar\WorkflowStartInterceptor $interceptor,
    ): void {
        invariant(
            $this->workflowStartInterceptor is null,
            'Queue already has a workflow start interceptor',
        );
        $this->workflowStartInterceptor = $interceptor;
    }

    public function interceptPlan(
        \Hacklar\Transaction $tx,
        string $id,
        \Hacklar\JobGroupPlan $plan,
    ): bool {
        $interceptor = $this->planInterceptor;
        if ($interceptor is null) return false;
        return self::commitCapture($tx, $interceptor(shape(
            'id' => $id,
            'plan' => $plan,
            'connection' => $this->connection,
            'queue' => $this->queue,
        )));
    }

    public function interceptGroup(
        \Hacklar\Transaction $tx,
        string $id,
        \Hacklar\JobGroupMode $mode,
        vec<\Hacklar\GroupEntry> $entries,
        ?\Hacklar\GroupEntry $onComplete,
        \Hacklar\JobGroupOptions $options = shape(),
    ): bool {
        $interceptor = $this->groupInterceptor;
        if ($interceptor is null) return false;
        return self::commitCapture($tx, $interceptor(shape(
            'id' => $id,
            'mode' => $mode,
            'entries' => $entries,
            'on_complete' => $onComplete,
            'available_at' => \time(),
            'delay' => 0,
            'connection' => $this->connection,
            'queue' => $this->queue,
            'options' => $options,
        )));
    }

    private function intercepted(
        ?\Hacklar\Transaction $tx,
        string $id,
        string $name,
        string $payload,
        int $at,
        int $delay,
        ?string $connection = null,
    ): bool {
        $interceptor = $this->interceptor;
        if (
            $interceptor is null ||
            $name === self::GROUP_JOB ||
            $this->isWorkflow($name)
        )
            return false;
        return self::commitCapture($tx, $interceptor(shape(
            'id' => $id,
            'name' => $name,
            'payload' => $payload,
            'available_at' => $at,
            'delay' => $delay,
            'connection' => $connection ?? $this->connection,
            'queue' => $this->queue,
        )));
    }

    private static function commitCapture(
        ?\Hacklar\Transaction $tx,
        ?(function(): void) $record,
    ): bool {
        if ($record is null) return false;
        if ($tx is null) $record();
        else $tx->afterCommit(async () ==> $record());
        return true;
    }

    private function capturedWorkflowStart(
        ?\Hacklar\Transaction $tx,
        string $id,
        string $name,
        string $payload,
        int $at,
        ?string $key,
        ?string $unique,
        dict<string, string> $attributes,
        bool $purge,
        ?string $context,
        vec<string> $tokens,
    ): bool {
        $interceptor = $this->workflowStartInterceptor;
        if ($interceptor is null) return false;
        $record = $interceptor(shape(
            'id' => $id,
            'name' => $name,
            'payload' => $payload,
            'available_at' => $at,
            'connection' => $this->connection,
            'queue' => $this->queue,
            'key' => $key,
            'unique' => $unique,
            'attributes' => $attributes,
            'purge' => $purge,
            'context' => $context,
            'tokens' => $tokens,
        ));
        if ($record is null) return false;
        foreach ($attributes as $label => $value) {
            invariant(
                Regex\matches($label, re'/^[a-z0-9_.-]{1,80}$/D') &&
                    Str\length($value) <= 255,
                'Invalid workflow attribute',
            );
        }
        foreach ($tokens as $token)
            invariant($token !== '', 'A workflow token is required');
        return self::commitCapture($tx, $record);
    }

    private function liveMessages(
        ?\Hacklar\Transaction $tx,
        vec<\Hacklar\QueueMessage> $messages,
    ): vec<\Hacklar\QueueMessage> {
        if ($this->interceptor is null) return $messages;
        return \HH\Lib\Vec\filter(
            $messages,
            $message ==> !$this->interceptMessage($tx, $message),
        );
    }

    private function interceptMessage(
        ?\Hacklar\Transaction $tx,
        \Hacklar\QueueMessage $message,
    ): bool {
        $at = $message['at'];
        return $this->intercepted(
            $tx,
            $message['id'],
            $message['name'],
            $message['payload'],
            $at,
            $at - ($message['queued_at'] ?? $at),
        );
    }

    private function includesWorkflow(vec<\Hacklar\QueueEntry> $entries): bool {
        return C\any(
            $entries,
            $entry ==> $entry['name'] === self::GROUP_JOB ||
                C\contains_key($this->flows, $entry['name']),
        );
    }

    private function batchDatabase(
        vec<\Hacklar\QueueEntry> $entries,
    ): \Illuminate\Database\Connection {
        if ($this->workflowStoreJob is null) return $this->db;
        $workflows = Vec\filter(
            $entries,
            $entry ==> C\contains_key($this->flows, $entry['name']),
        );
        if ($workflows === vec[]) return $this->db;
        invariant(
            C\count($workflows) === C\count($entries),
            'Queue jobs and workflows need separate batches when they use separate databases',
        );
        return $this->workflowDb;
    }

    private function messages(
        vec<\Hacklar\QueueEntry> $entries,
    ): vec<\Hacklar\QueueMessage> {
        $now = \time();
        return \HH\Lib\Vec\map($entries, $entry ==> {
            $delay = $entry['delay'] ?? 0;
            invariant(
                $delay >= 0 && $delay <= \PHP_INT_MAX - $now,
                'Invalid job delay',
            );
            return shape(
                'id' => $this->newId($entry['name']),
                'name' => $entry['name'],
                'payload' => $entry['payload'],
                'at' => $now + $delay,
                'queued_at' => $now,
            );
        });
    }

    public async function debounce(
        ?\Hacklar\Transaction $tx,
        string $name,
        string $key,
        string $payload,
        int $seconds,
        ?int $maxWait = null,
    ): Awaitable<string> {
        invariant(
            $seconds > 0 && ($maxWait is null || $maxWait > 0),
            'Invalid debounce interval',
        );
        invariant(
            $name !== self::DEBOUNCE_JOB &&
                C\contains_key($this->handlers, $name),
            'Expected a registered job handler',
        );
        if ($tx is null)
            return await $this->db->transaction(
                $scope ==> $this->debounce(
                    $scope,
                    $name,
                    $key,
                    $payload,
                    $seconds,
                    $maxWait,
                ),
                1,
                $this->db->dialect() === \Hacklar\Dialect::SQLITE,
            );
        if ($this->immediate is nonnull)
            return await $this->enqueueDispatch(
                $tx,
                $name,
                $payload,
                \time(),
                $seconds,
            );
        $parts = $this->legacyDefaultLane()
            ? vec[$name, $key]
            : vec[$this->route, $name, $key];
        $slot = \hash('sha256', \json_encode($parts) as string) as string;
        $generation = $this->newId($name);
        $now = \time();
        if (
            $this->intercepted(
                $tx,
                $generation,
                $name,
                $payload,
                $now + $seconds,
                $seconds,
            )
        )
            return $generation;
        await \Hacklar\Writes::insert(
            $tx,
            'lara_job_debounce',
            vec[
                dict[
                    'id' => $slot,
                    'generation' => $generation,
                    'started_at' => $now,
                ],
            ],
            dict['generation' => $generation],
        );
        $match =
            \Hacklar\Sql::raw(' WHERE id = ')->then(\Hacklar\Sql::value($slot));
        $row = (
            await $tx->execute(
                \Hacklar\Sql::raw('SELECT started_at FROM lara_job_debounce')
                    ->then($match),
            )
        )['rows'][0] ??
            null;
        $start = \Hacklar\Value::integer($row['started_at'] ?? null);
        if ($maxWait is nonnull && $start + $maxWait <= $now) {
            await $tx->execute(
                \Hacklar\Sql::raw('DELETE FROM lara_job_debounce')->then(
                    $match,
                ),
            );
            return await $this->store($tx, $generation, $name, $payload, $now);
        }
        $at = $now + $seconds;
        if ($maxWait is nonnull)
            $at = \HH\Lib\Math\minva($at, $start + $maxWait);
        $wire = \json_encode(
            vec[$slot, $generation, $name, \base64_encode($payload)],
        ) as string;
        return await $this->store(
            $tx,
            $generation,
            self::DEBOUNCE_JOB,
            $wire,
            $at,
        );
    }
    private static function envelope(string $json): vec<mixed> {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS) as vec<_>;
    }
    private async function runDebounced(string $wire): Awaitable<void> {
        $parts = self::envelope($wire);
        $id = $parts[1] as string;
        $match = \Hacklar\Sql::raw(' WHERE id = ')
            ->then(\Hacklar\Sql::value($parts[0] as string))
            ->then(\Hacklar\Sql::raw(' AND generation = '))
            ->then(\Hacklar\Sql::value($id));
        $row = (
            await $this->db
                ->execute(
                    \Hacklar\Sql::raw('SELECT id FROM lara_job_debounce')->then(
                        $match,
                    ),
                )
        )['rows'][0] ??
            null;
        if ($row is null) return;
        $resume = await $this->run(
            $id,
            $parts[2] as string,
            \base64_decode($parts[3] as string, true) as string,
        );
        if ($resume is nonnull)
            throw new \Hacklar\ReleaseJob(
                \HH\Lib\Math\maxva(0, $resume['at'] - \time()),
            );
        await $this->db
            ->execute(
                \Hacklar\Sql::raw('DELETE FROM lara_job_debounce')->then(
                    $match,
                ),
            );
    }

    public async function enqueue(
        \Hacklar\Executor $db,
        string $name,
        string $payload,
        int $at,
    ): Awaitable<string> {
        $now = \time();
        return await $this->enqueueDispatch(
            $db,
            $name,
            $payload,
            $at,
            $at <= $now ? 0 : $at - $now,
        );
    }

    private async function enqueueDispatch(
        \Hacklar\Executor $db,
        string $name,
        string $payload,
        int $at,
        int $delay,
    ): Awaitable<string> {
        if (C\contains_key($this->flows, $name)) {
            $driver = $this->workflowDriver;
            if ($driver is nonnull) {
                invariant(
                    $db is \Illuminate\Database\Connection,
                    'A non-SQL workflow driver owns its transaction',
                );
                return await $this->startDriverWorkflow(
                    $driver,
                    $this->newId($name),
                    $name,
                    $payload,
                    $driver->timestamp() + $delay,
                );
            }
            if ($db is \Illuminate\Database\Connection) {
                $stateDb =
                    $this->workflowStoreJob is null ? $db : $this->workflowDb;
                return await $stateDb->transaction(
                    $tx ==>
                        $this->enqueueWorkflow($tx, $name, $payload, $at, null),
                    1,
                    $stateDb->dialect() === \Hacklar\Dialect::SQLITE,
                );
            }
            $this->requireWorkflowTransaction($db);
            return
                await $this->enqueueWorkflow($db, $name, $payload, $at, null);
        }
        $id = $this->newId($name);
        $tx = $db is \Hacklar\Transaction ? $db : null;
        if ($this->intercepted($tx, $id, $name, $payload, $at, $delay))
            return $id;
        return
            await $this->storeDispatch($db, $id, $name, $payload, $at, $delay);
    }

    private async function storeDispatch(
        Executor $db,
        string $id,
        string $name,
        string $payload,
        int $at,
        int $delay,
    ): Awaitable<string> {
        $events = $this->enqueueEvents(vec[shape(
            'id' => $id,
            'name' => $name,
            'payload' => $payload,
            'at' => $at,
            'queued_at' => $at - $delay,
        )]);
        if ($events is nonnull) await $events->queueing();
        $stored = await $this->store($db, $id, $name, $payload, $at);
        if ($events is nonnull) await $events->queued($db);
        return $stored;
    }

    private function enqueueEvents(
        vec<QueueMessage> $messages,
    ): ?JobEnqueueEvents {
        $events = $this->deliveryEvents;
        if ($events is null || $this->immediate is nonnull) return null;
        $ordinary = Vec\filter($messages, $message ==> {
            $name = $message['name'];
            return $name !== self::GROUP_JOB &&
                $name !== self::DEBOUNCE_JOB &&
                !$this->isWorkflow($name);
        });
        return $ordinary === vec[]
            ? null
            : new JobEnqueueEvents(
                $events,
                $this->connection,
                $this->queue,
                $ordinary,
            );
    }

    public function startOnce(
        string $name,
        string $key,
        string $payload,
    ): Awaitable<string> {
        return $this->startWorkflow($name, $payload, $key);
    }

    public async function startUnique(
        string $name,
        string $key,
        string $payload,
        dict<string, string> $attributes = dict[],
        bool $purge = false,
        ?\Illuminate\Log\Context\Repository $context = null,
        vec<string> $tokens = vec[],
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<shape('id' => string, 'existing' => bool)> {
        invariant(
            C\contains_key($this->flows, $name) && $key !== '',
            'Expected registered workflow and nonempty unique key',
        );
        $encodedContext = $context?->encode('');
        $driver = $this->workflowDriver;
        if ($driver is nonnull) {
            invariant(
                $tx is null,
                'A non-SQL workflow driver owns its transaction',
            );
            $candidate = $this->newId($name);
            $id = await $this->startDriverWorkflow(
                $driver,
                $candidate,
                $name,
                $payload,
                $driver->timestamp(),
                null,
                $key,
                $attributes,
                $purge,
                $encodedContext,
                $tokens,
            );
            return shape('id' => $id, 'existing' => $id !== $candidate);
        }
        $stage = async (\Hacklar\Transaction $scope) ==> {
            $candidate = $this->newId($name);
            $id = await $this->enqueueWorkflow(
                $scope,
                $name,
                $payload,
                \time(),
                null,
                $attributes,
                $purge,
                $encodedContext,
                $tokens,
                $candidate,
                $key,
            );
            return shape('id' => $id, 'existing' => $id !== $candidate);
        };
        if ($tx is nonnull) {
            $this->requireWorkflowTransaction($tx);
            return await $tx->savepoint($stage);
        }
        $db = $this->workflowDb;
        return await $db->transaction(
            $stage,
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    public async function startWorkflow(
        string $name,
        string $payload,
        ?string $key,
        dict<string, string> $attributes = dict[],
        bool $purge = false,
        ?\Illuminate\Log\Context\Repository $context = null,
        vec<string> $tokens = vec[],
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<string> {
        invariant(
            $name !== self::GROUP_JOB &&
                C\contains_key($this->flows, $name) &&
                $key !== '',
            'Expected registered workflow and nonempty key',
        );
        $encodedContext = $context?->encode('');
        $driver = $this->workflowDriver;
        if ($driver is nonnull) {
            invariant(
                $tx is null,
                'A non-SQL workflow driver owns its transaction',
            );
            return await $this->startDriverWorkflow(
                $driver,
                $this->newId($name),
                $name,
                $payload,
                $driver->timestamp(),
                $key,
                null,
                $attributes,
                $purge,
                $encodedContext,
                $tokens,
            );
        }
        $stage = (\Hacklar\Transaction $scope) ==> $this->enqueueWorkflow(
            $scope,
            $name,
            $payload,
            \time(),
            $key,
            $attributes,
            $purge,
            $encodedContext,
            $tokens,
        );
        if ($tx is nonnull) {
            $this->requireWorkflowTransaction($tx);
            return await $tx->savepoint($stage);
        }
        $db = $this->workflowDb;
        return await $db->transaction(
            $stage,
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private async function startDriverWorkflow(
        \Laravel\Workflow\WorkflowDriver $driver,
        string $id,
        string $name,
        string $payload,
        int $at,
        ?string $key = null,
        ?string $unique = null,
        dict<string, string> $attributes = dict[],
        bool $purge = false,
        ?string $context = null,
        vec<string> $tokens = vec[],
    ): Awaitable<string> {
        if (
            $this->capturedWorkflowStart(
                null,
                $id,
                $name,
                $payload,
                $at,
                $key,
                $unique,
                $attributes,
                $purge,
                $context,
                $tokens,
            )
        ) return $id;
        return await $driver->start(shape(
            'id' => $id,
            'name' => $name,
            'route' => $this->workflowRoute(),
            'payload' => $payload,
            'context' => $context,
            'at' => $at,
            'key' => $key,
            'unique' => $unique,
            'attributes' => $attributes,
            'purge' => $purge,
            'tokens' => $tokens,
        ));
    }
    private async function enqueueWorkflow(
        \Hacklar\Executor $db,
        string $name,
        string $payload,
        int $at,
        ?string $key,
        dict<string, string> $attributes = dict[],
        bool $purge = false,
        ?string $context = null,
        vec<string> $tokens = vec[],
        ?string $candidate = null,
        ?string $unique = null,
    ): Awaitable<string> {
        $candidate ??= $this->newId($name);
        $tx = $db is \Hacklar\Transaction ? $db : null;
        if (
            $this->capturedWorkflowStart(
                $tx,
                $candidate,
                $name,
                $payload,
                $at,
                $key,
                $unique,
                $attributes,
                $purge,
                $context,
                $tokens,
            )
        ) return $candidate;
        if (
            $unique is nonnull &&
            $this->immediate !== \Hacklar\ImmediateQueue::DISCARD
        ) {
            invariant(
                $tx is nonnull,
                'Unique workflow starts require a transaction',
            );
            $existing = await \Laravel\Workflow\WorkflowStarts::reserve(
                $tx,
                $unique,
                $candidate,
            );
            if ($existing !== $candidate) return $existing;
        }
        $id = await \Laravel\Workflow\WorkflowRuns::create(
            $db,
            $candidate,
            $name,
            $key,
            $this->immediate === \Hacklar\ImmediateQueue::DISCARD,
        );
        if ($id !== $candidate) return $id;
        if ($this->immediate !== \Hacklar\ImmediateQueue::DISCARD) {
            await \Laravel\Workflow\WorkflowRuns::keepInput(
                $db,
                $id,
                $payload,
                $at,
                $purge,
                $this->workflowRoute(),
                $context,
            );
            if ($this->workflowStoreJob is nonnull)
                await \Laravel\Workflow\WorkflowRuns::setWakeDelivery(
                    $db as \Hacklar\Transaction,
                    $id,
                    $id,
                );
            if ($tokens !== vec[]) {
                invariant(
                    $db is \Hacklar\Transaction,
                    'Workflow token claims require a transaction',
                );
                foreach (Vec\sort(Vec\unique($tokens)) as $token)
                    await \Laravel\Workflow\WorkflowTokens::claim(
                        $db,
                        $id,
                        $token,
                    );
            }
        }
        await \Laravel\Workflow\WorkflowRuns::attributes($db, $id, $attributes);
        return await $this->stageWorkflowDelivery(
            $db,
            $id,
            $id,
            $name,
            0,
            $name,
            $at,
        );
    }

    private async function stageWorkflowDelivery(
        \Hacklar\Executor $scope,
        string $run,
        string $delivery,
        string $name,
        int $generation,
        string $legacyJob,
        int $at,
    ): Awaitable<string> {
        $kind = $this->workflowStoreJob;
        if ($kind is null) {
            $payload = $legacyJob === $name
                ? ''
                : self::workflowEnvelope($run, $name, $generation);
            return await $this->store(
                $scope,
                $delivery,
                $legacyJob,
                $payload,
                $at,
            );
        }
        $payload = self::workflowEnvelope($run, $name, $generation);
        if ($this->immediate is nonnull)
            return await $this->store($scope, $delivery, $kind, $payload, $at);
        await \Laravel\Workflow\WorkflowDispatches::put(
            $scope as \Hacklar\Transaction,
            $this->workflowRoute(),
            $run,
            shape(
                'id' => $delivery,
                'name' => $kind,
                'payload' => $payload,
                'at' => $at,
            ),
        );
        return $delivery;
    }

    public async function relayWorkflowDeliveries(): Awaitable<int> {
        if ($this->workflowStoreJob is null || $this->immediate is nonnull)
            return 0;
        $route = $this->workflowRoute();
        $stage = async (
            \Hacklar\Transaction $tx,
            \Hacklar\QueueMessage $message,
        ) ==> {
            await $this->store(
                $tx,
                $message['id'],
                $message['name'],
                $message['payload'],
                $message['at'],
            );
        };
        $driver = $this->workflowDriver;
        if ($driver is nonnull) {
            $kind = $this->workflowStoreJob as string;
            $pending = await $driver->pending($route, 8);
            foreach ($pending as $delivery) {
                invariant(
                    $route === $delivery['route'],
                    'Workflow delivery route changed',
                );
                $physical = $delivery['physical'];
                await \Laravel\Workflow\WorkflowDispatches::publish(
                    $this->db,
                    $route,
                    shape(
                        'id' => $physical,
                        'name' => $kind,
                        'payload' => self::workflowEnvelope(
                            $delivery['id'],
                            $delivery['name'],
                            $delivery['generation'],
                        ),
                        'at' => self::driverQueueTime($driver, $delivery['at']),
                    ),
                    $stage,
                );
                await $driver->published($delivery['id'], $physical);
            }
            return C\count($pending);
        }
        return await \Laravel\Workflow\WorkflowDispatches::relay(
            $this->workflowDb,
            $this->db,
            $route,
            $stage,
            8,
        );
    }
    private static function retryDelivery(
        string $run,
        int $generation,
    ): string {
        return \HH\Lib\Str\slice(
            \hash('sha256', $run.':'.(string)$generation) as string,
            0,
            48,
        );
    }

    private static function workflowEnvelope(
        string $id,
        string $name,
        int $generation,
    ): string {
        return \json_encode(vec[$id, $name, $generation]) as string;
    }

    private static function workflowTarget(
        \Hacklar\QueueJob $job,
    ): (string, string, int) {
        $kind = $job['name'];
        if (
            $kind !== self::WORKFLOW_RETRY_JOB &&
            $kind !== self::WORKFLOW_WAKE_JOB &&
            !self::storedWorkflowJob($kind)
        )
            return tuple($job['id'], $job['name'], 0);
        $data = self::envelope($job['payload']);
        $id = ($data[0] ?? null) as string;
        $name = ($data[1] ?? null) as string;
        $generation = ($data[2] ?? null) as int;
        if ($kind === self::WORKFLOW_RETRY_JOB)
            invariant(
                $generation > 0 &&
                    self::retryDelivery($id, $generation) === $job['id'],
                'Invalid workflow retry delivery',
            );
        else invariant($generation >= 0, 'Invalid workflow wake delivery');
        return tuple($id, $name, $generation);
    }

    private function isWorkflow(string $name): bool {
        return $name === self::WORKFLOW_RETRY_JOB ||
            $name === self::WORKFLOW_WAKE_JOB ||
            self::storedWorkflowJob($name) ||
            C\contains_key($this->flows, $name);
    }

    private static function storedWorkflowJob(string $name): bool {
        return \HH\Lib\Str\starts_with($name, self::WORKFLOW_STORE_PREFIX);
    }

    private function acceptsDelivery(string $name): bool {
        if (self::storedWorkflowJob($name))
            return $name === $this->workflowStoreJob;
        return $this->workflowStoreJob is null || !$this->isWorkflow($name);
    }

    private function deliveryFilter(): \Hacklar\Sql {
        $ordinary = \Hacklar\Sql::raw('name NOT LIKE ')->then(
            \Hacklar\Sql::value(self::WORKFLOW_STORE_PREFIX.'%'),
        );
        $kind = $this->workflowStoreJob;
        if ($kind is null) return $ordinary;
        $legacy = Vec\concat(
            vec[self::WORKFLOW_RETRY_JOB, self::WORKFLOW_WAKE_JOB],
            Vec\keys($this->flows),
        );
        return $ordinary->then(\Hacklar\Sql::raw(' AND NOT '))
            ->then(\Hacklar\Sql::inList('name', $legacy)->parens())
            ->then(\Hacklar\Sql::raw(' OR name = '))
            ->then(\Hacklar\Sql::value($kind))
            ->parens();
    }

    private async function stageWorkflowWake(): Awaitable<void> {
        if ($this->workflowDriver is nonnull) return;
        $split = $this->workflowStoreJob is nonnull;
        $legacy = !$split && $this->legacyDefaultLane();
        $db = $this->workflowDb;
        $route = $this->workflowRoute();
        $ids = await \Laravel\Workflow\WorkflowRuns::wakeCandidates(
            $db,
            $route,
            $legacy,
            8,
        );
        foreach ($ids as $id) {
            $staged = await $db->transaction(
                async $tx ==> {
                    $claim = await \Laravel\Workflow\WorkflowRuns::takeWake(
                        $tx,
                        $id,
                        $route,
                        $legacy,
                    );
                    if ($claim is null) return false;
                    invariant(
                        C\contains_key($this->flows, $claim['name']),
                        'Workflow handler is unavailable',
                    );
                    $previous =
                        await \Laravel\Workflow\WorkflowRuns::activeWake(
                            $tx,
                            $id,
                        );
                    $generation = $claim['generation'];
                    $delivery = SecureRandom\string(48, '0123456789abcdef');
                    await \Laravel\Workflow\WorkflowRuns::setWakeDelivery(
                        $tx,
                        $id,
                        $delivery,
                    );
                    await $this->stageWorkflowDelivery(
                        $tx,
                        $id,
                        $delivery,
                        $claim['name'],
                        $generation,
                        self::WORKFLOW_WAKE_JOB,
                        \time(),
                    );
                    if (!$split && $this->transport is null) {
                        $previous ??= $generation === 0
                            ? $id
                            : self::retryDelivery($id, $generation);
                        await $tx->execute(
                            \Hacklar\Sql::raw(
                                'DELETE FROM lara_jobs WHERE failed_at IS NULL AND id = ',
                            )
                                ->then(\Hacklar\Sql::value($previous))
                                ->then(\Hacklar\Sql::raw(' AND '))
                                ->then($this->partition()),
                        );
                    }
                    return true;
                },
                1,
                $db->dialect() === \Hacklar\Dialect::SQLITE,
            );
            if ($staged) return;
        }
    }

    public async function retryWorkflow(string $id): Awaitable<bool> {
        if ($this->immediate is nonnull) return false;
        $driver = $this->workflowDriver;
        if ($driver is nonnull)
            return await $driver->retry($id, $this->workflowRoute());
        $db = $this->workflowDb;
        $split = $this->workflowStoreJob is nonnull;
        return await $db->transaction(
            async $tx ==> {
                if (
                    (await \Laravel\Workflow\WorkflowRuns::find($tx, $id, true))
                        is null
                )
                    return false;
                $previousWake =
                    await \Laravel\Workflow\WorkflowRuns::activeWake($tx, $id);
                $name = await \Laravel\Workflow\WorkflowRuns::prepareRetry(
                    $tx,
                    $id,
                    $this->workflowRoute(),
                    !$split && $this->legacyDefaultLane(),
                );
                if ($name is null) return false;
                invariant(
                    C\contains_key($this->flows, $name),
                    'Workflow handler is unavailable',
                );
                $run = await \Laravel\Workflow\WorkflowRuns::find($tx, $id);
                $generation =
                    \Hacklar\Value::integer($run['retry_count'] ?? null);
                $delivery = self::retryDelivery($id, $generation);
                if ($split)
                    await \Laravel\Workflow\WorkflowRuns::setWakeDelivery(
                        $tx,
                        $id,
                        $delivery,
                    );
                await \Hacklar\Writes::insert(
                    $tx,
                    'lara_workflow_deliveries',
                    vec[
                        dict[
                            'id' => $delivery,
                            'run_id' => $id,
                            'generation' => $generation,
                        ],
                    ],
                );
                $previous = $previousWake ??
                    (
                        $generation === 1
                            ? $id
                            : self::retryDelivery($id, $generation - 1)
                    );
                $transport = $this->transport;
                if (
                    $split ||
                    (
                        $transport is nonnull &&
                        !($transport is \Illuminate\Queue\SqsQueue)
                    )
                ) {
                    $tx->afterCommit(async () ==> {
                        try {
                            await $this->retireFailedWorkflowDelivery(
                                $this->db,
                                $previous,
                            );
                        } catch (\Throwable $error) {
                            $this->logger?->log(
                                \Hacklar\LogLevel::WARNING,
                                'Could not retire the previous workflow delivery',
                                dict[
                                    'job_id' => $previous,
                                    'exception' => \get_class($error),
                                ],
                            );
                        }
                    });
                } else
                    await $this->retireFailedWorkflowDelivery($tx, $previous);
                await $this->stageWorkflowDelivery(
                    $tx,
                    $id,
                    $delivery,
                    $name,
                    $generation,
                    self::WORKFLOW_RETRY_JOB,
                    \time(),
                );
                return true;
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private async function retireFailedWorkflowDelivery(
        \Hacklar\Executor $db,
        string $id,
    ): Awaitable<void> {
        $transport = $this->transport;
        if ($transport is null) {
            await \Hacklar\QueueTransport::removeFailed(
                $db,
                'lara_jobs',
                $id,
                \time(),
                $this->partition(),
                \Hacklar\Sql::raw('failed_at <= '),
            );
        } else if ($transport is \Illuminate\Queue\SqsQueue) {
            await $transport->outbox()->forgetFailed($db, $id);
        } else await $transport->forgetFailed($id, \time());
    }

    public async function recoverWorkflows(
        int $limit,
        int $grace,
    ): Awaitable<int> {
        invariant(
            $limit > 0 && $grace >= 60,
            'Invalid workflow recovery bounds',
        );
        if ($this->immediate is nonnull) return 0;
        $now = \time();
        $driver = $this->workflowDriver;
        if ($driver is nonnull)
            return await $this->recoverDriverWorkflows(
                $driver,
                $driver->timestamp(),
                $limit,
                $this->transport is null ? 0 : $grace,
            );
        $db = $this->workflowDb;
        $split = $this->workflowStoreJob is nonnull;
        $transport = $this->transport;
        $graceCutoff = $now - $grace;
        $cutoff = $transport is null ? $now : $graceCutoff;
        $candidates = \Hacklar\Sql::raw(
            'SELECT r.id, i.recover_at FROM lara_workflow_runs r JOIN lara_workflow_inputs i ON r.id = i.run_id LEFT JOIN lara_workflow_deliveries d ON d.run_id = r.id AND d.generation = r.retry_count WHERE ',
        )
            ->then(
                \Hacklar\Sql::inList(
                    'state',
                    vec['queued', 'waiting', 'running'],
                ),
            )
            ->then(\Hacklar\Sql::raw(' AND i.recover_at <= '))
            ->then(\Hacklar\Sql::value($now))
            ->then(\Hacklar\Sql::raw(' AND (r.state <> '))
            ->then(\Hacklar\Sql::value('running'))
            ->then(\Hacklar\Sql::raw(' OR r.updated_at <= '))
            ->then(\Hacklar\Sql::value($graceCutoff))
            ->then(
                \Hacklar\Sql::raw(
                    ') AND COALESCE(r.resume_at, r.updated_at) <= ',
                ),
            )
            ->then(\Hacklar\Sql::value($cutoff));
        $route = \Hacklar\Sql::compare(
            'queue_route',
            \Hacklar\Comparison::EQ,
            $this->workflowRoute(),
        );
        if (!$split && $this->legacyDefaultLane())
            $route = \Hacklar\Sql::anyOf(
                vec[$route, \Hacklar\Sql::raw('queue_route IS NULL')],
            );
        $candidates = $candidates->then(\Hacklar\Sql::raw(' AND '))
            ->then($route->parens());
        if (!$split && $transport is null)
            $candidates = $candidates->then(\Hacklar\Sql::raw(
                ' AND NOT EXISTS (SELECT 1 FROM lara_jobs j WHERE j.id = COALESCE(i.active_delivery,d.id,r.id))',
            ));
        // The requested limit applies to restored work. Busy runs should not
        // occupy every slot ahead of an overdue run that can be restored.
        $pageSize = 100;
        $recovered = 0;
        $lastAt = null;
        $lastId = '';
        do {
            $page = $candidates;
            if ($lastAt is nonnull) {
                $after = \Hacklar\Sql::value($lastAt);
                $page = $page->then(\Hacklar\Sql::raw(' AND (i.recover_at > '))
                    ->then($after)
                    ->then(\Hacklar\Sql::raw(' OR (i.recover_at = '))
                    ->then($after)
                    ->then(\Hacklar\Sql::raw(' AND r.id > '))
                    ->then(\Hacklar\Sql::value($lastId))
                    ->then(\Hacklar\Sql::raw('))'));
            }
            $result = await $db->execute(
                $page->then(
                    \Hacklar\Sql::raw(' ORDER BY i.recover_at, r.id LIMIT '),
                )
                    ->then(\Hacklar\Sql::value($pageSize)),
            );
            foreach ($result['rows'] as $entry) {
                $lastAt = \Hacklar\Value::integer($entry['recover_at'] ?? null);
                $lastId = ($entry['id'] ?? null) as string;
                $restaged = await $this->recoverWorkflowDelivery(
                    $lastId,
                    $route,
                    $now,
                    $grace,
                    $cutoff,
                );
                if ($restaged) $recovered++;
                if ($recovered === $limit) return $recovered;
            }
        } while (C\count($result['rows']) === $pageSize);
        return $recovered;
    }

    private async function recoverDriverWorkflows(
        \Laravel\Workflow\WorkflowDriver $driver,
        int $now,
        int $limit,
        int $grace,
    ): Awaitable<int> {
        $found = 0;
        $after = null;
        $pageSize = 100;
        do {
            $runs = await $driver->recoverable(
                $this->workflowRoute(),
                $now,
                $grace,
                $pageSize,
                $after,
            );
            foreach ($runs as $run) {
                $id = $run['id'];
                $physical = $run['physical'];
                $after = $id;
                if (await $this->queuedWorkflowDelivery($this->db, $physical))
                    continue;
                if (await $driver->recover($id, $physical)) $found++;
                if ($found === $limit) return $found;
            }
        } while (C\count($runs) === $pageSize);
        return $found;
    }

    private async function queuedWorkflowDelivery(
        \Hacklar\Executor $db,
        string $id,
    ): Awaitable<bool> {
        $transport = $this->transport;
        if ($transport is nonnull)
            return await $transport->outbox()->staged($db, $id);
        $found = await $db->execute(
            \Hacklar\Sql::raw('SELECT id FROM lara_jobs WHERE id = ')->then(
                \Hacklar\Sql::value($id),
            ),
        );
        return $found['rows'] !== vec[];
    }

    private async function recoverWorkflowDelivery(
        string $id,
        \Hacklar\Sql $route,
        int $now,
        int $grace,
        int $cutoff,
    ): Awaitable<bool> {
        $db = $this->workflowDb;
        $split = $this->workflowStoreJob is nonnull;
        $lease = await \Laravel\Workflow\WorkflowLease::acquire(
            $db,
            $id,
            \Laravel\Workflow\WorkflowLease::DEFAULT_SECONDS,
        );
        if ($lease is null) return false;
        try {
            return await $db->transaction(
                async $tx ==> {
                    $run = await \Laravel\Workflow\WorkflowRuns::find(
                        $tx,
                        $id,
                        true,
                    );
                    if ($run is null) return false;
                    $name = ($run['name'] ?? null) as string;
                    if (!C\contains_key($this->flows, $name)) return false;
                    $state = ($run['state'] ?? null) as string;
                    $updated =
                        \Hacklar\Value::integer($run['updated_at'] ?? null);
                    if (
                        !C\contains(
                            keyset['queued', 'waiting', 'running'],
                            $state,
                        ) ||
                        ($state === 'running' && $updated > $now - $grace) ||
                        \Hacklar\Value::integer($run['resume_at'] ?? $updated) >
                            $cutoff
                    ) return false;
                    await $lease->check($tx);
                    $match = \Hacklar\Sql::raw(' WHERE run_id = ')->then(
                        \Hacklar\Sql::value($id),
                    );
                    $data = (
                        await $tx->execute(
                            \Hacklar\Sql::raw(
                                'SELECT recover_at, active_delivery FROM lara_workflow_inputs',
                            )
                                ->then($match)
                                ->then(\Hacklar\Sql::raw(' AND '))
                                ->then($route->parens()),
                        )
                    )['rows'][0] ??
                        null;
                    if (
                        $data is null ||
                        \Hacklar\Value::integer($data['recover_at'] ?? null) >
                            $now
                    ) return false;
                    $generation =
                        \Hacklar\Value::integer($run['retry_count'] ?? 0);
                    $wake = ($data['active_delivery'] ?? null) as ?string;
                    $delivery = $wake ??
                        (
                            $generation === 0
                                ? $id
                                : self::retryDelivery($id, $generation)
                        );
                    if ($split) {
                        $pending =
                            await \Laravel\Workflow\WorkflowDispatches::pending(
                                $tx,
                                $this->workflowRoute(),
                                $delivery,
                            );
                        if ($pending) return false;
                    }
                    $queue = $split ? $this->db : $tx;
                    if (
                        await $this->queuedWorkflowDelivery($queue, $delivery)
                    ) {
                        return false;
                    }
                    $job = $wake is nonnull
                        ? self::WORKFLOW_WAKE_JOB
                        : (
                            $generation === 0 ? $name : self::WORKFLOW_RETRY_JOB
                        );
                    if ($split) {
                        // A prior handoff receipt still names the lost physical job.
                        $delivery = SecureRandom\string(48, '0123456789abcdef');
                        await \Laravel\Workflow\WorkflowRuns::setWakeDelivery(
                            $tx,
                            $id,
                            $delivery,
                        );
                    }
                    await $this->stageWorkflowDelivery(
                        $tx,
                        $id,
                        $delivery,
                        $name,
                        $generation,
                        $job,
                        $now,
                    );
                    await $tx->execute(
                        \Hacklar\Sql::raw(
                            'UPDATE lara_workflow_inputs SET recover_at = ',
                        )
                            ->then(\Hacklar\Sql::value($now + $grace))
                            ->then($match),
                    );
                    await $lease->check($tx);
                    return true;
                },
                1,
                $db->dialect() === \Hacklar\Dialect::SQLITE,
            );
        } catch (\Laravel\Workflow\WorkflowLeaseLost $_) {
            return false;
        } finally {
            await $lease->release();
        }
    }

    private async function store(
        \Hacklar\Executor $db,
        string $id,
        string $name,
        string $payload,
        int $at,
    ): Awaitable<string> {
        if ($this->immediate is nonnull) {
            if ($this->immediate === \Hacklar\ImmediateQueue::SYNC) {
                $action = () ==> $this->runInline($id, $name, $payload);
                if ($db is \Hacklar\Transaction) $db->afterCommit($action);
                else await $action();
            }
            return $id;
        }
        $transport = $this->transport;
        if ($transport is nonnull) {
            await $transport->outbox()->put($db, $id, $name, $payload, $at);
            return $id;
        }
        await $this->insertJobs($db, vec[
            shape(
                'id' => $id,
                'name' => $name,
                'payload' => $payload,
                'at' => $at,
            ),
        ]);
        return $id;
    }
    private async function insertJobs(
        \Hacklar\Executor $db,
        vec<\Hacklar\QueueMessage> $messages,
    ): Awaitable<void> {
        $now = \time();
        foreach (\HH\Lib\Vec\chunk($messages, 100) as $batch) {
            $rows = \HH\Lib\Vec\map(
                $batch,
                $message ==> dict[
                    'id' => $message['id'],
                    'name' => $message['name'],
                    'queue_name' => $this->sqlPartition,
                    'payload' => $message['payload'],
                    'available' => $message['at'],
                    'attempts' => 0,
                    'queued_at' => $message['queued_at'] ?? $now,
                ],
            );
            await \Hacklar\Writes::insert($db, 'lara_jobs', $rows);
        }
    }
    private async function runInline(
        string $id,
        string $name,
        string $payload,
    ): Awaitable<void> {
        if ($name === self::GROUP_JOB) {
            await $this->runInlineGroup($id, $payload);
            return;
        }
        $policy = C\contains($this->typed, $name)
            ? $this->policy($name, $payload)
            : null;
        $queued = \time();
        $number = 1;
        do {
            $attempt = $policy is null
                ? null
                : $this->attemptFor($id, $name, $number, null, true);
            $delivery = $this->synchronousDelivery($id, $name, $number);
            if ($delivery is nonnull) await $delivery->processing();
            try {
                $attempt?->begin($policy?->timeoutMs ?? 60000);
                $run = () ==> $this->run(
                    $id,
                    $name,
                    $payload,
                    true,
                    $attempt,
                    $finished ==> $this->dispatchContinuation($finished),
                );
                $resume = await (
                    $delivery is null ? $run() : $delivery->measure($run)
                );
                if ($resume is nonnull) {
                    $number++;
                    if (
                        $policy is nonnull &&
                        !$policy->allows($number, $queued, $resume['at'])
                    )
                        throw new \Hacklar\JobAttemptsExhausted(
                            'Release exceeded the job retry budget',
                        );
                }
            } catch (\Throwable $failure) {
                if (
                    $attempt is nonnull &&
                    $this->settleMissingInline($attempt, $policy, $failure)
                ) return;
                if ($delivery is nonnull)
                    await $delivery->exceptionOccurred($failure);
                // A managed job's failed hook runs as it does for dispatchSync
                // and Laravel's sync queue, whether or not the job is typed.
                $reported = $attempt ??
                    (
                        C\contains_key($this->managed, $name)
                            ? $this->attemptFor($id, $name, $number, null, true)
                            : null
                    );
                if ($reported is nonnull)
                    await $this->reportFailure($reported, $payload, $failure);
                if ($delivery is nonnull) await $delivery->failed($failure);
                throw $failure;
            } finally {
                if ($delivery is nonnull)
                    await $delivery->completeSynchronous();
            }
            if ($resume is nonnull)
                await \HH\Asio\usleep(
                    1000000 * \HH\Lib\Math\maxva(0, $resume['at'] - \time()),
                );
        } while ($resume is nonnull);
    }

    private async function runInlineGroup(
        string $id,
        string $payload,
    ): Awaitable<void> {
        list($policy, $member) = await $this->policyForDelivery(
            $this->db,
            $id,
            self::GROUP_JOB,
            $payload,
        );
        if ($member is null) return;
        $queued = \time();
        $number = 1;
        do {
            $attempt =
                $this->attemptFor($id, $member['name'], $number, $member);
            $delivery =
                $this->synchronousDelivery($id, $member['name'], $number);
            if ($delivery is nonnull) await $delivery->processing();
            try {
                $attempt->begin($policy->timeoutMs ?? 60000);
                $run = () ==> $this->runGroup($payload, $attempt, true);
                $resume = await (
                    $delivery is null ? $run() : $delivery->measure($run)
                );
                if ($resume is nonnull && !$resume['suspended']) {
                    $number++;
                    if (!$policy->allows($number, $queued, $resume['at']))
                        throw new \Hacklar\JobAttemptsExhausted(
                            'Release exceeded the job retry budget',
                        );
                }
            } catch (\Throwable $failure) {
                if (
                    $failure is \Hacklar\JobModelMissing &&
                    !$policy->failWhenMissingModels
                ) {
                    if (await $this->groups()->skipDelivery($payload, $id))
                        $this->emitMissing($attempt);
                    return;
                }
                if ($delivery is nonnull)
                    await $delivery->exceptionOccurred($failure);
                if (
                    await $this->groups()->failDelivery($payload, $failure, $id)
                ) {
                    if ($failure is \Hacklar\JobModelMissing)
                        $this->emitMissing($attempt, $failure);
                    await $this->reportFailure(
                        $attempt,
                        $member['payload'],
                        $failure,
                    );
                    if ($delivery is nonnull) await $delivery->failed($failure);
                }
                throw $failure;
            } finally {
                if ($delivery is nonnull)
                    await $delivery->completeSynchronous();
            }
            if ($resume is nonnull)
                await \HH\Asio\usleep(
                    1000000 * \HH\Lib\Math\maxva(0, $resume['at'] - \time()),
                );
        } while ($resume is nonnull);
    }

    public function registered(string $name): bool {
        return $name === self::GROUP_JOB ||
            self::storedWorkflowJob($name) ||
            C\contains_key($this->managed, $name) ||
            C\contains_key($this->contextual, $name) ||
            C\contains_key($this->handlers, $name) ||
            C\contains_key($this->flows, $name);
    }
    private function newId(string $name): string {
        invariant($this->registered($name), 'Unknown job');
        return SecureRandom\string(48, '0123456789abcdef');
    }

    public async function clear(): Awaitable<?int> {
        if ($this->immediate is nonnull) return 0;
        $transport = $this->transport;
        if ($transport is nonnull) {
            $removed = await $transport->clear();
            $staged = await $transport->outbox()->clear($this->db);
            return $removed is null ? null : $removed + $staged;
        }
        $query = \Hacklar\Sql::raw(
            'DELETE FROM lara_jobs WHERE failed_at IS NULL AND (reserved = 0 OR available <= ',
        )
            ->then(\Hacklar\Sql::value(\time()))
            ->then(\Hacklar\Sql::raw(') AND '))
            ->then($this->partition());
        return (await $this->db->execute($query))['affected'];
    }

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        if ($this->immediate is nonnull)
            return shape(
                'ready' => 0,
                'delayed' => 0,
                'reserved' => 0,
                'failed' => 0,
            );
        $now = \time();
        $transport = $this->transport;
        if ($transport is nonnull) {
            $status = await $transport->status();
            list($ready, $delayed) = await $transport->outbox()
                ->counts($this->db, $now);
            $status['ready'] += $ready;
            $status['delayed'] += $delayed;
            return $status;
        }
        $query = \Hacklar\Sql::raw(
            'SELECT CASE WHEN failed_at IS NOT NULL AND failed_at <= ',
        )
            ->then(\Hacklar\Sql::value($now))
            ->then(\Hacklar\Sql::raw(' THEN 3 WHEN available <= '))
            ->then(\Hacklar\Sql::value($now))
            ->then(\Hacklar\Sql::raw(
                ' THEN 0 WHEN reserved = 0 THEN 1 ELSE 2 END AS status, COUNT(*) AS total FROM lara_jobs WHERE ',
            ))
            ->then($this->partition())
            ->then(\Hacklar\Sql::raw(' GROUP BY status'));
        $rows = await $this->db->execute($query);
        $counts = dict[];
        foreach ($rows['rows'] as $row)
            $counts[\Hacklar\Value::integer($row['status'] ?? null)] =
                \Hacklar\Value::integer($row['total'] ?? 0);
        return shape(
            'ready' => $counts[0] ?? 0,
            'delayed' => $counts[1] ?? 0,
            'reserved' => $counts[2] ?? 0,
            'failed' => $counts[3] ?? 0,
        );
    }

    public function failedJobs(): QueueFailedJobProvider {
        return new QueueFailedJobProvider(
            $this,
            $this->connection,
            $this->queue,
            $this->deliveryEvents,
        );
    }

    private function failedQuery(Sql $columns, ?string $id = null): Sql {
        $query = Sql::raw('SELECT ')->then($columns)
            ->then(Sql::raw(' FROM lara_jobs WHERE failed_at <= '))
            ->then(Sql::value(\time()))
            ->then(Sql::raw(' AND '))
            ->then($this->partition());
        if ($id is nonnull)
            $query =
                $query->then(Sql::raw(' AND id = '))->then(Sql::value($id));
        return $query;
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        if ($this->immediate is nonnull) return vec[];
        $transport = $this->transport;
        if ($transport is nonnull) return await $transport->failed();
        $result = await $this->db->execute(
            $this->failedQuery(Sql::raw('id, name, attempts'))
                ->then(Sql::raw(' ORDER BY available, id')),
        );
        $failed = vec[];
        foreach ($result['rows'] as $row) {
            $row['attempts'] =
                \Hacklar\Value::integer($row['attempts'] ?? null);
            $failed[] = $row;
        }
        return $failed;
    }

    public async function failedData(
        ?string $id = null,
    ): Awaitable<vec<FailedJobData>> {
        if ($this->immediate is nonnull) return vec[];
        $transport = $this->transport;
        if ($transport is nonnull) return await $transport->failedData($id);
        $query = $this
            ->failedQuery(
                Sql::raw('id, name, attempts, payload, failed_at'),
                $id,
            )
            ->then(Sql::raw(' ORDER BY available, id'));
        return Vec\map(
            (await $this->db->execute($query))['rows'],
            FailedJob::data<>,
        );
    }

    public async function failedCount(): Awaitable<int> {
        if ($this->immediate is nonnull) return 0;
        $transport = $this->transport;
        if ($transport is nonnull) return await $transport->failedCount();
        $row = (
            await $this->db
                ->execute($this->failedQuery(Sql::raw('COUNT(*) AS total')))
        )['rows'][0] ??
            null;
        return Value::integer($row['total'] ?? 0);
    }

    public async function forgetFailed(
        ?string $id,
        int $before,
    ): Awaitable<int> {
        invariant($before <= \time(), 'Cutoff cannot be in the future');
        if ($this->immediate is nonnull) return 0;
        $transport = $this->transport;
        if ($transport is nonnull)
            return await $transport->forgetFailed($id, $before);
        return await \Hacklar\QueueTransport::removeFailed(
            $this->db,
            'lara_jobs',
            $id,
            $before,
            $this->partition(),
            \Hacklar\Sql::raw('failed_at <= '),
        );
    }

    public async function retry(string $id): Awaitable<bool> {
        if ($this->immediate is nonnull) return false;
        $driver = $this->workflowDriver;
        if ($driver is nonnull) {
            $run = await $driver->find($id);
            if ($run is nonnull) return await $this->retryWorkflow($id);
        } else {
            $run = await \Laravel\Workflow\WorkflowRuns::find(
                $this->workflowDb,
                $id,
            );
            if ($run is nonnull) return await $this->retryWorkflow($id);
            $row = (
                await $this->workflowDb->execute(
                    \Hacklar\Sql::raw(
                        'SELECT r.id FROM lara_workflow_deliveries d JOIN lara_workflow_runs r ON r.id = d.run_id AND r.retry_count = d.generation WHERE d.id = ',
                    )->then(\Hacklar\Sql::value($id))
                        ->then(\Hacklar\Sql::raw(
                            ' UNION ALL SELECT d.run_id AS id FROM lara_workflow_wake_deliveries d JOIN lara_workflow_inputs i ON i.run_id = d.run_id AND i.active_delivery = d.id WHERE d.id = ',
                        ))
                        ->then(\Hacklar\Sql::value($id)),
                )
            )['rows'][0] ??
                null;
            if ($row is nonnull)
                return
                    await $this->retryWorkflow(($row['id'] ?? null) as string);
        }
        $transport = $this->transport;
        if ($transport is nonnull) {
            if (!await $transport->retry($id)) return false;
            await $this->clearErrors($id);
            return true;
        }
        $result = await $this->db->execute(
            \Hacklar\Sql::raw(
                'UPDATE lara_jobs SET available = 0, attempts = 0, reserved = 0, failed_at = NULL, queued_at = ',
            )
                ->then(\Hacklar\Sql::value(\time()))
                ->then(\Hacklar\Sql::raw(' WHERE id = '))
                ->then(\Hacklar\Sql::value($id))
                ->then(\Hacklar\Sql::raw(' AND failed_at <= '))
                ->then(\Hacklar\Sql::value(\time()))
                ->then(\Hacklar\Sql::raw(' AND '))
                ->then($this->partition()),
        );
        if ($result['affected'] !== 1) return false;
        await $this->clearErrors($id);
        return true;
    }
    private function runGroup(
        string $payload,
        \Hacklar\JobAttempt $attempt,
        bool $lastAttempt,
    ): Awaitable<?\Hacklar\JobResume> {
        return $this->groups()->run(
            $attempt,
            $payload,
            (string $id, string $name, string $input, string $initial) ==>
                $this->run(
                    $this->isWorkflow($name) ? $initial : $id,
                    $name,
                    $input,
                    $lastAttempt,
                    $attempt,
                ),
        );
    }

    private async function dispatchContinuation(
        \Hacklar\JobAttempt $attempt,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<void> {
        $steps = $attempt->standaloneSteps();
        if ($steps !== vec[])
            await $this->groups()
                ->dispatchPlan(
                    new \Hacklar\JobGroupPlan(
                        \Hacklar\JobGroupMode::CHAIN,
                        $steps,
                    ),
                    $tx,
                );
    }

    private async function run(
        string $id,
        string $name,
        string $payload,
        bool $lastAttempt = true,
        ?\Hacklar\JobAttempt $execution = null,
        ?(function(\Hacklar\JobAttempt): Awaitable<void>) $complete = null,
    ): Awaitable<?\Hacklar\JobResume> {
        $delivery = $id;
        $stored = self::storedWorkflowJob($name);
        $wake = $name === self::WORKFLOW_WAKE_JOB || $stored;
        list($logicalId, $resolvedName, $expectedRetry) = self::workflowTarget(
            shape(
                'id' => $id,
                'name' => $name,
                'payload' => $payload,
                'token' => '',
            ),
        );
        $id = $logicalId;
        $name = $resolvedName;
        $number = $execution?->number ?? 1;
        $connection = $execution?->connection ?? $this->connection;
        $inline = $execution is null;
        $log = $this->logger?->withContext(dict[
            'job' => $name,
            'job_id' => $id,
            'queue' => $this->queue,
            'connection' => $connection,
            'attempt' => $number,
        ]);
        $this->emit('started', $id, $name, $connection, $number);
        $driver = $this->workflowDriver;
        if ($driver is nonnull && $stored)
            return await $this->runDriverWorkflow(
                $driver,
                $id,
                $delivery,
                $name,
                $expectedRetry,
                $execution,
            );
        $tracked = false;
        $lease = null;
        try {
            $flow = $this->flows[$name] ?? null;
            if ($flow is nonnull) {
                $record = await \Laravel\Workflow\WorkflowRuns::find(
                    $this->workflowDb,
                    $id,
                );
                if ($record is nonnull) {
                    // A recovered wakeup can overlap a provider delivery for the same run.
                    $lease = await \Laravel\Workflow\WorkflowLease::acquire(
                        $this->workflowDb,
                        $id,
                        \Laravel\Workflow\WorkflowLease::DEFAULT_SECONDS,
                    );
                    if ($lease is null)
                        return shape(
                            'at' => \time() + ($wake ? 1 : 60),
                            'suspended' => true,
                        );
                    $record = await \Laravel\Workflow\WorkflowRuns::find(
                        $this->workflowDb,
                        $id,
                    );
                }
                if ($record is null) {
                    if ($expectedRetry > 0 || $wake) return null;
                    if (
                        await \Laravel\Workflow\WorkflowRuns::retired(
                            $this->workflowDb,
                            $id,
                        )
                    )
                        return null;
                }
                if (
                    $record is nonnull &&
                    \Hacklar\Value::integer($record['retry_count'] ?? 0) !==
                        $expectedRetry
                ) return null;
                $state = $record['state'] ?? null;
                if ($state === 'completed' || $state === 'cancelled') {
                    $this->emit($state, $id, $name, $connection, $number);
                    return null;
                }
                $tracked = $record is nonnull;
                $workflowContext = null;
                if ($tracked) {
                    $input = await \Laravel\Workflow\WorkflowRuns::advanceInput(
                        $this->workflowDb,
                        $id,
                        $payload,
                        $expectedRetry,
                        $delivery,
                        $lease,
                    );
                    if ($input is null) return null;
                    $payload = $input['payload'];
                    $workflowContext = $input['context'];
                    $log = $log?->forContext($workflowContext);
                }
                $output = await $flow(
                    new \Laravel\Workflow\Workflow(
                        $this->workflowDb,
                        $id,
                        $tracked,
                        $expectedRetry,
                        $workflowContext,
                        $lease,
                    ),
                    $payload,
                );
                $execution?->check();
                if ($tracked) {
                    $done = await \Laravel\Workflow\WorkflowRuns::transition(
                        $this->workflowDb,
                        $id,
                        'completed',
                        $output,
                        null,
                        $expectedRetry,
                        $delivery,
                        $lease,
                        $this->workflowStoreJob is nonnull,
                    );
                    if ($done is nonnull)
                        await $this->workflowEvents
                            ->publishCompleted($done['run'], $output);
                }
            } else {
                $context = $this->jobContext($name, $payload);
                if ($context is nonnull) $log = $log?->forContext($context[0]);
                if ($execution is null) {
                    $execution = $this->attemptFor(
                        $id,
                        $name,
                        1,
                        null,
                        $complete is nonnull,
                    );
                    $execution->begin(
                        $this->policy($name, $payload)->timeoutMs ?? 60000,
                    );
                }
                await $this->executeAttempt($execution, $payload, $context);
                if ($complete is nonnull) await $complete($execution);
            }
            $this->emit('completed', $id, $name, $connection, $number);
            $log?->log(\Hacklar\LogLevel::INFO, 'Job completed');
            return null;
        } catch (\Hacklar\ReleaseJob $released) {
            $this->emit('released', $id, $name, $connection, $number);
            $at = \time() + $released->delay;
            if ($tracked)
                return await $this->suspendWorkflow(
                    $id,
                    new \Laravel\Workflow\WorkflowSuspended($at),
                    $expectedRetry,
                    $lease,
                );
            return shape(
                'at' => $at,
                'suspended' => $this->isWorkflow($name),
            );
        } catch (\Hacklar\DeleteJob $_) {
            if ($complete is nonnull && $execution is nonnull)
                await $complete($execution);
            $this->emit('deleted', $id, $name, $connection, $number);
            return null;
        } catch (\Hacklar\JobModelMissing $missing) {
            // The queue policy decides whether this delivery is skipped or fails.
            throw $missing;
        } catch (\Laravel\Workflow\WorkflowCancelled $_) {
            $this->emit('cancelled', $id, $name, $connection, $number);
            return null;
        } catch (\Laravel\Workflow\WorkflowLeaseLost $lost) {
            if (!$tracked && $lease is null) throw $lost;
            return self::lostLease();
        } catch (\Laravel\Workflow\WorkflowSuspended $wait) {
            $this->emit('released', $id, $name, $connection, $number);
            if (!$this->isWorkflow($name)) throw $wait;
            $resume = shape('at' => $wait->resumeAt, 'suspended' => true);
            if ($tracked)
                $resume = await $this->suspendWorkflow(
                    $id,
                    $wait,
                    $expectedRetry,
                    $lease,
                );
            $log?->log(
                \Hacklar\LogLevel::INFO,
                'Workflow suspended',
                dict['resume_at' => $resume['at'] ?? null],
            );
            return $resume;
        } catch (\Throwable $failure) {
            $this->emit('failed', $id, $name, $connection, $number, $failure);
            if ($tracked && $lease is nonnull) {
                try {
                    if (
                        $lastAttempt ||
                        $failure is \Laravel\Workflow\PermanentStepFailure ||
                        $failure is \Hacklar\FailJob
                    )
                        await $this->failWorkflow(
                            $id,
                            $failure,
                            $expectedRetry,
                            $delivery,
                            $lease,
                            $payload,
                        );
                    else
                        await \Laravel\Workflow\WorkflowRuns::recordRetry(
                            $this->workflowDb,
                            $id,
                            $expectedRetry,
                            \get_class($failure),
                            $lease,
                        );
                } catch (\Laravel\Workflow\WorkflowLeaseLost $_) {
                    return self::lostLease();
                }
            }
            if ($inline)
                $log?->log(
                    \Hacklar\LogLevel::ERROR,
                    'Job failed',
                    dict['exception' => \get_class($failure)],
                );
            throw $failure;
        } finally {
            if ($lease is nonnull) await $lease->release();
        }
    }

    private async function runDriverWorkflow(
        \Laravel\Workflow\WorkflowDriver $driver,
        string $id,
        string $delivery,
        string $name,
        int $generation,
        ?\Hacklar\JobAttempt $attempt,
    ): Awaitable<?\Hacklar\JobResume> {
        $ttl = \Laravel\Workflow\WorkflowLease::DEFAULT_SECONDS;
        $claim = await $driver->claim($id, $delivery, $generation, $ttl);
        if ($claim['status'] === \Laravel\Workflow\DriverClaimStatus::STALE)
            return null;
        if ($claim['status'] === \Laravel\Workflow\DriverClaimStatus::BUSY) {
            $due = $claim['run']['at'] ?? $driver->timestamp();
            return shape(
                'at' => \HH\Lib\Math\maxva(
                    \time() + 1,
                    self::driverQueueTime($driver, $due),
                ),
                'suspended' => true,
            );
        }
        $run = $claim['run'];
        $lease = $claim['lease'];
        invariant(
            $run is nonnull && $lease is nonnull,
            'Invalid workflow driver claim',
        );
        if ($run['name'] !== $name) {
            await $driver->release($id, $lease);
            throw new \LogicException('Unexpected workflow delivery name');
        }
        return await $this->runClaimedDriverWorkflow(
            $driver,
            $run,
            $lease,
            $attempt,
        );
    }

    private async function runClaimedDriverWorkflow(
        \Laravel\Workflow\WorkflowDriver $driver,
        \Laravel\Workflow\DriverRun $run,
        string $lease,
        ?\Hacklar\JobAttempt $attempt,
    ): Awaitable<?\Hacklar\JobResume> {
        $id = $run['id'];
        $delivery = $run['physical'];
        $name = $run['name'];
        $generation = $run['generation'];
        $ttl = \Laravel\Workflow\WorkflowLease::DEFAULT_SECONDS;
        $timer = new \Laravel\Task\TaskContext();
        $renewal = $this->renewDriverLease($driver, $id, $lease, $ttl, $timer);
        try {
            invariant(
                $run['route'] === $this->workflowRoute(),
                'Unexpected workflow delivery route',
            );
            $flow = $this->flows[$name] ?? null;
            invariant($flow is nonnull, 'Workflow handler is unavailable');
            $input = $run['payload'];
            invariant($input is nonnull, 'Active workflow input is missing');
            $info = self::driverRunInfo($run);
            $output = null;
            $failure = null;
            $state = 'completed';
            $at = null;
            $waits = vec[];
            try {
                $output = await $flow(
                    new \Laravel\Workflow\Workflow(
                        $this->db,
                        $id,
                        true,
                        $generation,
                        $info->context,
                        null,
                        $driver,
                        $lease,
                    ),
                    $input,
                );
                $attempt?->check();
            } catch (\Laravel\Workflow\WorkflowSuspended $waiting) {
                $state = 'waiting';
                $at = $waiting->resumeAt;
                $waits = $waiting->waits;
            } catch (\Hacklar\ReleaseJob $released) {
                $state = 'waiting';
                $at = $driver->timestamp() + $released->delay;
            } catch (\Hacklar\DeleteJob $_) {
            } catch (\Laravel\Workflow\WorkflowCancelled $_) {
                return null;
            } catch (\Laravel\Workflow\WorkflowLeaseLost $_) {
                return await $this->lostDriverLease($driver, $id, $delivery);
            } catch (\Throwable $error) {
                $failure = $error;
                $output = null;
                if (
                    $error is \Laravel\Workflow\PermanentStepFailure ||
                    $error is \Hacklar\InvalidJobPayload ||
                    $error is \Hacklar\FailJob ||
                    $run['errors'] + 1 >= 3
                ) {
                    $state = 'failed';
                } else {
                    $state = 'retrying';
                    $at = $driver->timestamp() +
                        ($this->transport?->retryAfter() ?? 60);
                }
            }
            $reason = $failure is null ? null : \get_class($failure);
            $committed = await $driver->finish(
                $id,
                $lease,
                $state,
                $output,
                $reason,
                $at,
                $waits,
            );
            if ($committed is null)
                return await $this->lostDriverLease($driver, $id, $delivery);
            $connection = $attempt?->connection ?? $this->connection;
            $number = $run['errors'] + 1;
            if ($state === 'completed') {
                $this->emit('completed', $id, $name, $connection, $number);
                await $this->workflowEvents
                    ->publishCompleted(
                        self::driverRunInfo($committed),
                        $output,
                    );
            } else if ($failure is nonnull) {
                $this->emit(
                    'failed',
                    $id,
                    $name,
                    $connection,
                    $number,
                    $failure,
                );
                if ($state === 'failed')
                    await $this->publishWorkflowFailure(
                        self::driverRunInfo($committed),
                        $failure,
                        $input,
                    );
            } else {
                $this->emit('released', $id, $name, $connection, $number);
            }
            return null;
        } finally {
            $timer->cancel();
            await $renewal;
            await $driver->release($id, $lease);
        }
    }

    private async function renewDriverLease(
        \Laravel\Workflow\WorkflowDriver $driver,
        string $id,
        string $lease,
        int $ttl,
        \Laravel\Task\TaskContext $timer,
    ): Awaitable<void> {
        $interval = \HH\Lib\Math\int_div($ttl * 1000, 4);
        try {
            while (true) {
                await $timer->pause($interval);
                if (!await $driver->renew($id, $lease, $ttl)) return;
            }
        } catch (\Laravel\Task\TaskCancelled $_) {
        } catch (\Throwable $failure) {
            $this->logger?->log(
                \Hacklar\LogLevel::WARNING,
                'Could not renew workflow driver lease',
                dict['run_id' => $id, 'exception' => \get_class($failure)],
            );
        }
    }

    private async function lostDriverLease(
        \Laravel\Workflow\WorkflowDriver $driver,
        string $id,
        string $delivery,
    ): Awaitable<?\Hacklar\JobResume> {
        $latest = await $driver->find($id);
        if (
            $latest is null ||
            $latest['physical'] !== $delivery ||
            C\contains(
                keyset['completed', 'cancelled', 'failed'],
                $latest['state'],
            )
        ) return null;
        return self::lostLease();
    }

    private static function driverQueueTime(
        \Laravel\Workflow\WorkflowDriver $driver,
        int $at,
    ): int {
        return \time() + \HH\Lib\Math\maxva(0, $at - $driver->timestamp());
    }

    private async function suspendWorkflow(
        string $id,
        \Laravel\Workflow\WorkflowSuspended $wait,
        int $generation,
        ?\Laravel\Workflow\WorkflowLease $lease,
    ): Awaitable<?\Hacklar\JobResume> {
        try {
            $resume = await \Laravel\Workflow\WorkflowRuns::suspend(
                $this->workflowDb,
                $id,
                $wait,
                $generation,
                $lease,
            );
            return $resume is null
                ? null
                : shape('at' => $resume, 'suspended' => true);
        } catch (\Laravel\Workflow\WorkflowLeaseLost $_) {
            return self::lostLease();
        }
    }

    private static function lostLease(): \Hacklar\JobResume {
        return shape('at' => \time() + 5, 'suspended' => true);
    }

    private async function failWorkflow(
        string $id,
        \Throwable $failure,
        int $expectedRetry,
        string $delivery,
        \Laravel\Workflow\WorkflowLease $lease,
        string $legacyInput = '',
    ): Awaitable<void> {
        $terminal = await \Laravel\Workflow\WorkflowRuns::transition(
            $this->workflowDb,
            $id,
            'failed',
            null,
            \get_class($failure),
            $expectedRetry,
            $delivery,
            $lease,
            $this->workflowStoreJob is nonnull,
        );
        if ($terminal is null) return;
        await $this->publishWorkflowFailure(
            $terminal['run'],
            $failure,
            $terminal['input'] ?? $legacyInput,
        );
    }

    private async function publishWorkflowFailure(
        \Laravel\Workflow\WorkflowRunInfo $run,
        \Throwable $failure,
        string $input,
    ): Awaitable<void> {
        $hook = $this->onWorkflowFailed[$run->name] ?? null;
        if ($hook is nonnull) {
            try {
                await $hook(
                    new \Laravel\Workflow\WorkflowFailed($run, $failure),
                    $input,
                );
            } catch (\Throwable $hookError) {
                try {
                    $this->logger
                        ?->forContext($run->context)
                        ?->log(
                            \Hacklar\LogLevel::ERROR,
                            'Workflow failure hook failed',
                            dict[
                                'run_id' => $run->id,
                                'exception' => \get_class($hookError),
                            ],
                        );
                } catch (\Throwable $_) {
                    // A broken reporting sink must not suppress the terminal event.
                }
            }
        }
        await $this->workflowEvents->publishFailed($run, $failure);
    }

    private async function settleWorkflowFailure(
        \Hacklar\QueueJob $job,
        \Throwable $failure,
    ): Awaitable<void> {
        list($id, $_name, $generation) = self::workflowTarget($job);
        $run =
            await \Laravel\Workflow\WorkflowRuns::find($this->workflowDb, $id);
        if (
            $run is null ||
            C\contains(
                keyset['completed', 'cancelled', 'failed'],
                ($run['state'] ?? null) as string,
            )
        ) return;
        $lease = await \Laravel\Workflow\WorkflowLease::acquire(
            $this->workflowDb,
            $id,
            \Laravel\Workflow\WorkflowLease::DEFAULT_SECONDS,
        );
        if ($lease is null) return;
        try {
            await $this->failWorkflow(
                $id,
                $failure,
                $generation,
                $job['id'],
                $lease,
            );
        } catch (\Laravel\Workflow\WorkflowLeaseLost $_) {
            // Another worker may still finish the run. Recovery can requeue it if needed.
        } finally {
            await $lease->release();
        }
    }

    private function errorCounter(): \Illuminate\Cache\Repository {
        return new \Illuminate\Cache\Repository(
            new \Illuminate\Cache\DatabaseStore($this->db, 'lara_cache'),
        );
    }

    private function errorKey(string $id): string {
        return 'queue-errors:'.$this->route.':'.$id;
    }

    private async function clearErrors(string $id): Awaitable<void> {
        await $this->errorCounter()->forget($this->errorKey($id));
    }

    private static function completed(): \Hacklar\JobDecision {
        return shape(
            'disposition' => \Hacklar\JobDisposition::COMPLETED,
            'at' => null,
            'failure' => null,
        );
    }

    private function emitMissing(
        \Hacklar\JobAttempt $attempt,
        ?\Hacklar\JobModelMissing $failure = null,
    ): void {
        $this->emit(
            $failure is null ? 'deleted' : 'failed',
            $attempt->id,
            $attempt->name,
            $attempt->connection,
            $attempt->number,
            $failure,
        );
    }

    private function settleMissingInline(
        \Hacklar\JobAttempt $attempt,
        ?\Hacklar\JobPolicy $policy,
        \Throwable $failure,
    ): bool {
        if (!($failure is \Hacklar\JobModelMissing) || $policy is null)
            return false;
        $dropped = !$policy->failWhenMissingModels;
        $this->emitMissing($attempt, $dropped ? null : $failure);
        return $dropped;
    }

    private async function decide(
        \Hacklar\QueueJob $job,
        \Hacklar\JobAttempt $execution,
        \Hacklar\JobPolicy $policy,
        int $defaultDelay,
        ?\Hacklar\GroupMember $member,
        ?(function(\Hacklar\JobAttempt): Awaitable<void>) $complete = null,
        ?JobDeliveryEvents $events = null,
    ): Awaitable<\Hacklar\JobDecision> {
        if ($events is nonnull) await $events->processing();
        $group = $job['name'] === self::GROUP_JOB;
        if ($group && $member is null) return self::completed();
        $driverJob = $this->workflowDriver is nonnull &&
            self::storedWorkflowJob($job['name']);
        $now = \time();
        $queuedAt = $job['queued_at'] ?? $now;
        $number = $execution->number;
        $next = $number + 1;
        if (!$driverJob && !$policy->allows($number, $queuedAt, $now)) {
            if ($this->isWorkflow($job['name'])) {
                list($id, $_name, $_generation) = self::workflowTarget($job);
                $active = await \Laravel\Workflow\WorkflowRuns::activeWake(
                    $this->workflowDb,
                    $id,
                );
                if ($active is nonnull && $active !== $job['id'])
                    return self::completed();
            }
            return shape(
                'disposition' => \Hacklar\JobDisposition::FAILED,
                'at' => null,
                'failure' => new \Hacklar\JobAttemptsExhausted(
                    'Job retry budget exhausted',
                ),
            );
        }
        $failure = null;
        $resume = null;
        $timeout = $policy->timeoutMs ?? 60000;
        try {
            $execution->begin($timeout);
            $last = !$policy->allows($next, $queuedAt, $now);
            $events?->start();
            if ($group)
                $resume =
                    await $this->runGroup($job['payload'], $execution, $last);
            else
                $resume = await $this->run(
                    $job['id'],
                    $job['name'],
                    $job['payload'],
                    $last,
                    $execution,
                    $complete,
                );
        } catch (\Hacklar\JobModelMissing $error) {
            return $policy->failWhenMissingModels
                ? shape(
                    'disposition' => \Hacklar\JobDisposition::FAILED,
                    'at' => null,
                    'failure' => $error,
                )
                : shape(
                    'disposition' => \Hacklar\JobDisposition::SKIPPED,
                    'at' => null,
                    'failure' => null,
                );
        } catch (\Throwable $error) {
            $failure = $error;
        } finally {
            $events?->finish();
        }
        if ($failure is null && $resume is null) return self::completed();
        if ($resume is nonnull && $resume['suspended'])
            return shape(
                'disposition' => \Hacklar\JobDisposition::SUSPENDED,
                'at' => $resume['at'],
                'failure' => null,
            );
        $at = $resume['at'] ?? null;
        $backoff = null;
        if ($at is null) {
            $backoff = $policy->delay($number, $defaultDelay);
            $at = \time() + $backoff;
        }
        $terminal = (!$driverJob && !$policy->allows($next, $queuedAt, $at)) ||
            $failure is \Hacklar\FailJob ||
            $failure is \Hacklar\InvalidJobPayload ||
            $failure is \Laravel\Workflow\PermanentStepFailure ||
            ($failure is JobTimeout && $policy->failOnTimeout);
        $limit = $policy->maxErrors;
        if (!$terminal && $limit is nonnull && $failure is nonnull) {
            $counter = $this->errorCounter();
            await $counter->add(
                $this->errorKey($job['id']),
                0,
                ($policy->retryFor ?? 2592000) + 86400,
            );
            $errors = await $counter->increment($this->errorKey($job['id']));
            invariant($errors is int, 'Missing job exception counter');
            $terminal = $errors >= $limit;
        }
        if ($terminal) {
            $decision = shape(
                'disposition' => \Hacklar\JobDisposition::FAILED,
                'at' => null,
                'failure' => $failure ??
                    new \Hacklar\JobAttemptsExhausted(
                        'Release exceeded the job retry budget',
                    ),
            );
        } else {
            $decision = shape(
                'disposition' => \Hacklar\JobDisposition::POSTPONED,
                'at' => $at,
                'failure' => $failure,
            );
            if ($backoff is nonnull) $decision['backoff'] = $backoff;
        }
        if ($failure is JobTimeout) $decision['timeout_ms'] = $timeout;
        return $decision;
    }

    private async function settled(
        \Hacklar\QueueJob $job,
        \Hacklar\JobAttempt $attempt,
        \Hacklar\JobPolicy $policy,
        \Hacklar\JobDecision $decision,
        ?\Hacklar\GroupMember $member,
        ?JobDeliveryEvents $events,
    ): Awaitable<void> {
        $kind = $decision['disposition'];
        if (
            $kind === \Hacklar\JobDisposition::FAILED ||
            $kind === \Hacklar\JobDisposition::COMPLETED ||
            $kind === \Hacklar\JobDisposition::SKIPPED
        ) {
            if ($policy->maxErrors is nonnull)
                await $this->clearErrors($job['id']);
        }
        $failure = $decision['failure'];
        if ($kind === \Hacklar\JobDisposition::SKIPPED)
            $this->emitMissing($attempt);
        if ($kind === \Hacklar\JobDisposition::FAILED && $failure is nonnull) {
            if ($failure is \Hacklar\JobModelMissing)
                $this->emitMissing($attempt, $failure);
            if (
                $this->isWorkflow($job['name']) && $this->workflowDriver is null
            ) {
                await $this->settleWorkflowFailure($job, $failure);
            }
            await $this->reportFailure(
                $attempt,
                $member['payload'] ?? $job['payload'],
                $failure,
            );
        }
        if ($events is nonnull) await $events->settled($decision);
        if ($failure is nonnull) {
            $this->logger?->log(
                $kind === \Hacklar\JobDisposition::FAILED
                    ? \Hacklar\LogLevel::ERROR
                    : \Hacklar\LogLevel::WARNING,
                $kind === \Hacklar\JobDisposition::FAILED
                    ? 'Job failed'
                    : 'Job will retry',
                dict[
                    'job' => $attempt->name,
                    'job_id' => $job['id'],
                    'attempt' => $attempt->number,
                    'queue' => $this->queue,
                    'connection' => $this->connection,
                    'retry_at' => $decision['at'],
                    'exception' => \get_class($failure),
                ],
            );
            throw $failure;
        }
    }

    private async function reportFailure(
        \Hacklar\JobAttempt $attempt,
        string $payload,
        \Throwable $failure,
    ): Awaitable<void> {
        if (
            $failure is \Hacklar\JobModelMissing ||
            $failure is \Hacklar\InvalidJobPayload
        ) return;
        $failed = $this->onFailed[$attempt->name] ?? null;
        if ($failed is null) return;
        try {
            await $failed($attempt, $payload, $failure);
        } catch (\Throwable $error) {
            $this->logger
                ?->log(
                    \Hacklar\LogLevel::ERROR,
                    'Job failure callback failed',
                    dict[
                        'job_id' => $attempt->id,
                        'exception' => \get_class($error),
                    ],
                );
        }
    }

    private function reservation(
        \Hacklar\JobPolicy $policy,
        int $default,
    ): int {
        $timeout = $policy->timeoutMs;
        return $timeout is null || $timeout === 0
            ? $default
            : \HH\Lib\Math\maxva(
                $default,
                (int)\HH\Lib\Math\ceil($timeout / 1000.0) + 5,
            );
    }

    private async function completeBrokerContinuation(
        \Hacklar\JobAttempt $attempt,
        string $route,
    ): Awaitable<void> {
        $steps = $attempt->standaloneSteps();
        if ($steps === vec[]) return;
        await $this->db->transaction(
            $tx ==> \Hacklar\JobContinuation::stage(
                $tx,
                $route,
                $attempt->id,
                $this->groups(),
                $steps,
            ),
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    public async function workOne(
        ?Dispatcher<WorkerEvent> $events = null,
    ): Awaitable<bool> {
        $events ??= $this->deliveryEvents;
        if ($events is null) return await $this->workOneWithEvents(null);
        $delivery =
            new JobDeliveryEvents($events, $this->connection, $this->queue);
        try {
            return await $this->workOneWithEvents($delivery);
        } catch (\Throwable $failure) {
            $delivery->recordFailure($failure);
            throw $failure;
        } finally {
            await $delivery->attempted();
        }
    }

    private async function workOneWithEvents(
        ?JobDeliveryEvents $delivery,
    ): Awaitable<bool> {
        if ($this->immediate is nonnull) return false;
        $worker = WorkerOptionsContext::current();
        if ($this->flows !== dict[]) {
            await $this->stageWorkflowWake();
            await $this->relayWorkflowDeliveries();
        }
        $transport = $this->transport;
        if ($transport is nonnull)
            await $transport->outbox()->relay($this->db, $transport);
        if ($delivery is nonnull) await $delivery->popping();
        if ($transport is nonnull) {
            $job = await $transport->claim();
            if ($job is null) return false;
            if ($delivery is nonnull) await $delivery->popped($job);
            if (!$this->acceptsDelivery($job['name'])) {
                await $transport->postpone($job, \time() + 1);
                return true;
            }
            $route = C\contains_key($this->managed, $job['name'])
                ? $this->connection."\0".$this->queue."\0".$this->route
                : null;
            if ($route is nonnull) {
                $settled = await \Hacklar\JobContinuation::settled(
                    $this->db,
                    $route,
                    $job['id'],
                );
                if ($settled) {
                    await $transport->finish($job, null);
                    return true;
                }
            }
            list($policy, $member) = await $this->policyForDelivery(
                $this->db,
                $job['id'],
                $job['name'],
                $job['payload'],
                $worker,
            );
            if ($member is null && $job['name'] === self::GROUP_JOB) {
                $misrouted = await $this->groups()
                    ->misroutedDelivery($this->db, $job['payload'], $job['id']);
                if ($misrouted) {
                    await $transport->postpone($job, \time() + 1);
                    $this->logger?->log(
                        \Hacklar\LogLevel::WARNING,
                        'Group delivery received on another queue route',
                        dict[
                            'job_id' => $job['id'],
                            'connection' => $this->connection,
                            'queue' => $this->queue,
                        ],
                    );
                    return true;
                }
            }
            $attempt = $this->attemptFor(
                $job['id'],
                $member['name'] ?? $job['name'],
                $job['attempts'] ?? 1,
                $member,
                $route is nonnull,
            );
            $visibility = $transport->retryAfter();
            $lease = $this->reservation($policy, $visibility);
            if ($lease > $visibility) await $transport->hold($job, $lease);
            $decision = await $this->decide(
                $job,
                $attempt,
                $policy,
                $visibility,
                $member,
                $route is null
                    ? null
                    : (\Hacklar\JobAttempt $finished) ==>
                        $this->completeBrokerContinuation($finished, $route),
                $delivery,
            );
            if (
                $route is nonnull &&
                $decision['disposition'] !== \Hacklar\JobDisposition::COMPLETED
            ) {
                $settled = await \Hacklar\JobContinuation::settled(
                    $this->db,
                    $route,
                    $job['id'],
                );
                if ($settled) $decision = self::completed();
            }
            $delivery?->recordFailure($decision['failure']);
            switch ($decision['disposition']) {
                case \Hacklar\JobDisposition::FAILED:
                    if ($job['name'] === self::GROUP_JOB) {
                        $won = await $this->groups()->failDelivery(
                            $job['payload'],
                            $decision['failure'] as nonnull,
                            $job['id'],
                        );
                        if (!$won) {
                            await $transport->finish($job, null);
                            $decision = self::completed();
                            break;
                        }
                    }
                    await $transport->reject($job, $decision['failure']);
                    break;
                case \Hacklar\JobDisposition::SKIPPED:
                    if ($job['name'] === self::GROUP_JOB) {
                        if (
                            !await $this->groups()
                                ->skipDelivery($job['payload'], $job['id'])
                        )
                            $decision = self::completed();
                    }
                    await $transport->finish($job, null);
                    break;
                case \Hacklar\JobDisposition::POSTPONED:
                    await $transport->postpone($job, $decision['at'] as int);
                    break;
                case \Hacklar\JobDisposition::SUSPENDED:
                case \Hacklar\JobDisposition::COMPLETED:
                    await $transport->finish($job, $decision['at']);
                    break;
            }
            await $this->settled(
                $job,
                $attempt,
                $policy,
                $decision,
                $member,
                $delivery,
            );
            return true;
        }

        $claimed = await $this->db->transaction(
            async $tx ==> {
                $sql = \Hacklar\Sql::raw(
                    'SELECT * FROM lara_jobs WHERE failed_at IS NULL AND available <= ',
                )
                    ->then(\Hacklar\Sql::value(\time()))
                    ->then(\Hacklar\Sql::raw(' AND '))
                    ->then($this->partition())
                    ->then(\Hacklar\Sql::raw(' AND '))
                    ->then($this->deliveryFilter())
                    ->then(
                        \Hacklar\Sql::raw(' ORDER BY available, id LIMIT 1'),
                    );
                if ($tx->dialect() === \Hacklar\Dialect::MYSQL)
                    $sql = $sql->then(\Hacklar\Sql::raw(' FOR UPDATE'));
                $row = (await $tx->execute($sql))['rows'][0] ?? null;
                if ($row is null) return null;
                $name = ($row['name'] ?? null) as string;
                $payload = ($row['payload'] ?? null) as string;
                $id = ($row['id'] ?? null) as string;
                list($policy, $member) = await $this->policyForDelivery(
                    $tx,
                    $id,
                    $name,
                    $payload,
                    $worker,
                );
                $now = \time();
                $lease = $now + $this->reservation($policy, 60);
                $queuedAt = \Hacklar\Value::integer($row['queued_at'] ?? $now);
                await $tx->execute(
                    \Hacklar\Sql::raw(
                        'UPDATE lara_jobs SET attempts = attempts + 1, reserved = 1, available = ',
                    )
                        ->then(\Hacklar\Sql::value($lease))
                        ->then(\Hacklar\Sql::raw(', queued_at = '))
                        ->then(\Hacklar\Sql::value($queuedAt))
                        ->then(\Hacklar\Sql::raw(' WHERE id = '))
                        ->then(\Hacklar\Sql::value($id)),
                );
                return tuple(
                    shape(
                        'id' => $id,
                        'name' => $name,
                        'payload' => $payload,
                        'token' => (string)$lease,
                        'queued_at' => $queuedAt,
                        'attempts' =>
                            \Hacklar\Value::integer($row['attempts'] ?? null) +
                            1,
                    ),
                    $policy,
                    $member,
                );
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
        if ($claimed is null) return false;
        list($job, $policy, $member) = $claimed;
        if ($delivery is nonnull) await $delivery->popped($job);
        $standalone = C\contains_key($this->managed, $job['name']);
        $attempt = $this->attemptFor(
            $job['id'],
            $member['name'] ?? $job['name'],
            $job['attempts'],
            $member,
            $standalone,
        );
        $lease = \Hacklar\Sql::raw(' WHERE id = ')
            ->then(\Hacklar\Sql::value($job['id']))
            ->then(\Hacklar\Sql::raw(' AND attempts = '))
            ->then(\Hacklar\Sql::value($job['attempts']))
            ->then(\Hacklar\Sql::raw(' AND available = '))
            ->then(\Hacklar\Sql::value((int)$job['token']));
        $continuation = new \HH\Lib\Ref<?bool>(null);
        $complete = async (\Hacklar\JobAttempt $finished) ==> {
            if ($finished->standaloneSteps() === vec[]) return;
            $continuation->value = await $this->db->transaction(
                async $tx ==> {
                    $removed = await $tx->execute(
                        \Hacklar\Sql::raw('DELETE FROM lara_jobs')->then(
                            $lease,
                        ),
                    );
                    if ($removed['affected'] !== 1) return false;
                    await $this->dispatchContinuation($finished, $tx);
                    return true;
                },
                1,
                $this->db->dialect() === \Hacklar\Dialect::SQLITE,
            );
        };
        $decision = await $this->decide(
            $job,
            $attempt,
            $policy,
            60,
            $member,
            $standalone ? $complete : null,
            $delivery,
        );
        $delivery?->recordFailure($decision['failure']);
        if ($continuation->value is nonnull) {
            if ($continuation->value)
                await $this->settled(
                    $job,
                    $attempt,
                    $policy,
                    $decision,
                    $member,
                    $delivery,
                );
            return true;
        }
        $kind = $decision['disposition'];
        switch ($kind) {
            case \Hacklar\JobDisposition::COMPLETED:
            case \Hacklar\JobDisposition::SKIPPED:
                $update = \Hacklar\Sql::raw('DELETE FROM lara_jobs');
                break;
            case \Hacklar\JobDisposition::FAILED:
                $update = \Hacklar\Sql::raw(
                    'UPDATE lara_jobs SET reserved = 0, failed_at = ',
                )
                    ->then(\Hacklar\Sql::value(\time()));
                break;
            case \Hacklar\JobDisposition::POSTPONED:
                $update = \Hacklar\Sql::raw(
                    'UPDATE lara_jobs SET reserved = 0, available = ',
                )
                    ->then(\Hacklar\Sql::value($decision['at']));
                break;
            case \Hacklar\JobDisposition::SUSPENDED:
                $update = \Hacklar\Sql::raw(
                    'UPDATE lara_jobs SET reserved = 0, attempts = 0, available = ',
                )->then(\Hacklar\Sql::value($decision['at']));
                break;
        }
        $update = $update->then($lease);
        if (
            (
                $kind === \Hacklar\JobDisposition::FAILED ||
                $kind === \Hacklar\JobDisposition::SKIPPED
            ) &&
            $job['name'] === self::GROUP_JOB
        ) {
            $applied = await $this->db->transaction(
                async $tx ==> {
                    $result = await $tx->execute($update);
                    if ($result['affected'] !== 1) return null;
                    if ($kind === \Hacklar\JobDisposition::SKIPPED) {
                        $skipped = await $this->groups()
                            ->settleMissing($tx, $job['payload'], $job['id']);
                        return $skipped ? $decision : self::completed();
                    }
                    $won = await $this->groups()->settleFailure(
                        $tx,
                        $job['payload'],
                        $decision['failure'] as nonnull,
                        $job['id'],
                    );
                    if ($won) return $decision;
                    await $tx->execute(
                        \Hacklar\Sql::raw('DELETE FROM lara_jobs')->then(
                            $lease,
                        ),
                    );
                    return self::completed();
                },
                1,
                $this->db->dialect() === \Hacklar\Dialect::SQLITE,
            );
        } else {
            $updated = await $this->db->execute($update);
            $applied = $updated['affected'] === 1 ? $decision : null;
        }
        if ($applied is nonnull)
            await $this->settled(
                $job,
                $attempt,
                $policy,
                $applied,
                $member,
                $delivery,
            );
        return true;
    }
}
