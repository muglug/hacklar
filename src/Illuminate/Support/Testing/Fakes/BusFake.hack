namespace Illuminate\Support\Testing\Fakes;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{QueuedCommand, Transaction};
use type Illuminate\Bus\{
    Batch,
    BatchJob,
    BatchRepository,
    Chainable,
    ChainedBatch,
    PendingBatch,
};
use type Illuminate\Contracts\Bus\{Command, DispatchResult, QueueingDispatcher};
use type Illuminate\Foundation\Bus\PendingChain;

// Filters recorded commands.
// Filters recorded commands: each is a QueuedCommand or a closure, the
// variants of Command<T>, kept as mixed since Command<T> is invariant.
type BusCommandFilter = (function(mixed): bool);

// What assertDispatched() and its kin take after the command name: a
// filter, or (assertDispatched only) a count.
case type BusFakeCallback = BusCommandFilter | int;

// An entry of assertChained(): a job name, or a truth test for a batch.
case type ExpectedChainLink = string | ChainedBatchTruthTest;

// What assertBatched() takes: a truth test, or the jobs to compare.
case type ExpectedBatch = (function(PendingBatchFake): bool)
| vec<ExpectedBatchJob>;

/**
 * Laravel's bus fake. Commands are named by their job name (QueuedCommand's
 * entry name), where Laravel uses class names; closures are named
 * 'Closure', as get_class() names them in Laravel. Which commands are faked
 * is chosen by name (Laravel also takes closures). A faked dispatchNow()
 * still runs its closure, since it has to return the closure's result.
 * Laravel's serializeAndRestore(), pipeThrough(), map() and the command
 * handler lookups belong to its dispatcher's handler mapping, which Hack's
 * dispatcher does not have, and are not ported. Failed assertions throw
 * invariant violations.
 */
final class BusFake implements QueueingDispatcher, Fake {
    protected vec<string> $jobsToDispatch = vec[];

    protected BatchRepository $batchRepository;

    protected dict<string, vec<mixed>> $commands = dict[];

    protected dict<string, vec<mixed>> $commandsSync = dict[];

    protected dict<string, vec<mixed>> $commandsAfterResponse = dict[];

    protected vec<PendingBatchFake> $batches = vec[];

    public function __construct(
        public ?QueueingDispatcher $dispatcher = null,
        protected vec<string> $jobsToFake = vec[],
        ?BatchRepository $batchRepository = null,
    ) {
        $this->batchRepository = $batchRepository ?? new BatchRepositoryFake();
    }

    // Specify the jobs that should be dispatched instead of faked.
    public function except(string ...$jobsToDispatch): this {
        $this->jobsToDispatch =
            Vec\concat($this->jobsToDispatch, $jobsToDispatch);
        return $this;
    }

    // Assert a command was dispatched, by a filter or a number of times.
    public function assertDispatched(
        string $command,
        ?BusFakeCallback $callback = null,
    ): void {
        if ($callback is int) {
            $this->assertDispatchedTimes($command, $callback);
            return;
        }
        invariant(
            !C\is_empty($this->dispatched($command, $callback)) ||
                !C\is_empty(
                    $this->dispatchedAfterResponse($command, $callback),
                ) ||
                !C\is_empty($this->dispatchedSync($command, $callback)),
            '%s',
            'The expected ['.$command.'] job was not dispatched.',
        );
    }

    public function assertDispatchedOnce(string $command): void {
        $this->assertDispatchedTimes($command, 1);
    }

    public function assertDispatchedTimes(
        string $command,
        int $times = 1,
    ): void {
        $count = C\count($this->dispatched($command)) +
            C\count($this->dispatchedAfterResponse($command)) +
            C\count($this->dispatchedSync($command));
        invariant(
            $times === $count,
            '%s',
            'The expected ['.
            $command.
            '] job was pushed '.
            self::times($count).
            ' instead of '.
            self::times($times).
            '.',
        );
    }

    public function assertNotDispatched(
        string $command,
        ?BusCommandFilter $callback = null,
    ): void {
        invariant(
            C\is_empty($this->dispatched($command, $callback)) &&
                C\is_empty(
                    $this->dispatchedAfterResponse($command, $callback),
                ) &&
                C\is_empty($this->dispatchedSync($command, $callback)),
            '%s',
            'The unexpected ['.$command.'] job was dispatched.',
        );
    }

    public function assertNothingDispatched(): void {
        $names = Vec\unique(Vec\concat(
            Vec\keys($this->commands),
            Vec\keys($this->commandsSync),
            Vec\keys($this->commandsAfterResponse),
        ));
        invariant(
            C\is_empty($names),
            '%s',
            "The following jobs were dispatched unexpectedly:\n\n- ".
            Str\join($names, "\n- ").
            "\n",
        );
    }

    public function assertDispatchedSync(
        string $command,
        ?BusFakeCallback $callback = null,
    ): void {
        if ($callback is int) {
            $this->assertDispatchedSyncTimes($command, $callback);
            return;
        }
        invariant(
            !C\is_empty($this->dispatchedSync($command, $callback)),
            '%s',
            'The expected ['.$command.'] job was not dispatched synchronously.',
        );
    }

    public function assertDispatchedSyncTimes(
        string $command,
        int $times = 1,
    ): void {
        $count = C\count($this->dispatchedSync($command));
        invariant(
            $times === $count,
            '%s',
            'The expected ['.
            $command.
            '] job was synchronously pushed '.
            self::times($count).
            ' instead of '.
            self::times($times).
            '.',
        );
    }

    public function assertNotDispatchedSync(
        string $command,
        ?BusCommandFilter $callback = null,
    ): void {
        invariant(
            C\is_empty($this->dispatchedSync($command, $callback)),
            '%s',
            'The unexpected ['.$command.'] job was dispatched synchronously.',
        );
    }

    public function assertDispatchedAfterResponse(
        string $command,
        ?BusFakeCallback $callback = null,
    ): void {
        if ($callback is int) {
            $this->assertDispatchedAfterResponseTimes($command, $callback);
            return;
        }
        invariant(
            !C\is_empty($this->dispatchedAfterResponse($command, $callback)),
            '%s',
            'The expected ['.
            $command.
            '] job was not dispatched after sending the response.',
        );
    }

    public function assertDispatchedAfterResponseTimes(
        string $command,
        int $times = 1,
    ): void {
        $count = C\count($this->dispatchedAfterResponse($command));
        invariant(
            $times === $count,
            '%s',
            'The expected ['.
            $command.
            '] job was pushed '.
            self::times($count).
            ' instead of '.
            self::times($times).
            '.',
        );
    }

    public function assertNotDispatchedAfterResponse(
        string $command,
        ?BusCommandFilter $callback = null,
    ): void {
        invariant(
            C\is_empty($this->dispatchedAfterResponse($command, $callback)),
            '%s',
            'The unexpected ['.
            $command.
            '] job was dispatched after sending the response.',
        );
    }

    /**
     * Assert a chain was dispatched: the first entry names the dispatched
     * job, the rest name the jobs chained onto it, or test a chained batch.
     */
    public function assertChained(vec<ExpectedChainLink> $expectedChain): void {
        $first = C\firstx($expectedChain);
        $rest = Vec\drop($expectedChain, 1);
        $command = $first is string ? $first : ChainedBatch::JOB;
        $candidates = $this->dispatched(
            $command,
            $first is ChainedBatchTruthTest
                ? $job ==> $job is QueuedCommand &&
                    $first->test(
                        ChainedBatch::fromQueuedCommand($job)->toPendingBatch(),
                    )
                : null,
        );
        invariant(
            !C\is_empty($candidates),
            '%s',
            'The expected ['.$command.'] job was not dispatched.',
        );
        invariant(
            C\any(
                $candidates,
                $job ==>
                    $job is QueuedCommand && self::chainMatches($job, $rest),
            ),
            '%s',
            'The expected chain was not dispatched.',
        );
    }

    public function assertNothingChained(): void {
        $this->assertNothingDispatched();
    }

    // Assert a command was dispatched without a chain.
    public function assertDispatchedWithoutChain(
        string $command,
        ?BusCommandFilter $callback = null,
    ): void {
        invariant(
            C\any(
                $this->dispatched($command, $callback),
                $job ==> !($job is QueuedCommand) || C\is_empty($job->chained),
            ),
            '%s',
            'The expected ['.
            $command.
            '] job was not dispatched without a chain.',
        );
    }

    // A truth test for a batch in assertChained().
    public function chainedBatch(
        (function(PendingBatch): bool) $callback,
    ): ChainedBatchTruthTest {
        return new ChainedBatchTruthTest($callback);
    }

    public function assertBatched(ExpectedBatch $callback): void {
        $test = $callback is vec<_>
            ? (PendingBatchFake $batch) ==> $batch->hasJobs($callback)
            : $callback;
        invariant(
            !C\is_empty($this->batched($test)),
            '%s',
            'The expected batch was not dispatched.',
        );
    }

    public function assertBatchCount(int $count): void {
        invariant(
            C\count($this->batches) === $count,
            '%s',
            'Failed asserting that '.
            C\count($this->batches).
            ' batches were dispatched instead of '.
            $count.
            '.',
        );
    }

    public function assertNothingBatched(): void {
        $names = Vec\flatten(Vec\map(
            $this->batches,
            $batch ==> Vec\map($batch->jobs, PendingBatchFake::jobName<>),
        ));
        invariant(
            C\is_empty($this->batches),
            '%s',
            "The following batched jobs were dispatched unexpectedly:\n\n- ".
            Str\join($names, "\n- ").
            "\n",
        );
    }

    public function assertNothingPlaced(): void {
        $this->assertNothingDispatched();
        $this->assertNothingBatched();
    }

    public function dispatched(
        string $command,
        ?BusCommandFilter $callback = null,
    ): vec<mixed> {
        return self::matching($this->commands[$command] ?? vec[], $callback);
    }

    public function dispatchedSync(
        string $command,
        ?BusCommandFilter $callback = null,
    ): vec<mixed> {
        return
            self::matching($this->commandsSync[$command] ?? vec[], $callback);
    }

    public function dispatchedAfterResponse(
        string $command,
        ?BusCommandFilter $callback = null,
    ): vec<mixed> {
        return self::matching(
            $this->commandsAfterResponse[$command] ?? vec[],
            $callback,
        );
    }

    public function batched(
        (function(PendingBatchFake): bool) $callback,
    ): vec<PendingBatchFake> {
        return Vec\filter($this->batches, $callback);
    }

    public function hasDispatched(string $command): bool {
        return !C\is_empty($this->commands[$command] ?? vec[]);
    }

    public function hasDispatchedSync(string $command): bool {
        return !C\is_empty($this->commandsSync[$command] ?? vec[]);
    }

    public function hasDispatchedAfterResponse(string $command): bool {
        return !C\is_empty($this->commandsAfterResponse[$command] ?? vec[]);
    }

    public async function dispatch<T>(
        Command<T> $command,
    ): Awaitable<DispatchResult<T>> {
        if ($this->shouldFakeJob($command)) {
            $this->commands = self::record($this->commands, $command);
            return shape();
        }
        return await $this->dispatcher()->dispatch($command);
    }

    public async function dispatchSync<T>(
        Command<T> $command,
        ?Transaction $transaction = null,
    ): Awaitable<?T> {
        if ($this->shouldFakeJob($command)) {
            $this->commandsSync = self::record($this->commandsSync, $command);
            return null;
        }
        return await $this->dispatcher()->dispatchSync($command, $transaction);
    }

    public async function dispatchNow<T>(
        (function(): Awaitable<T>) $command,
    ): Awaitable<T> {
        if ($this->shouldFakeJob($command)) {
            $this->commands = self::record($this->commands, $command);
            return await $command();
        }
        return await $this->dispatcher()->dispatchNow($command);
    }

    public async function dispatchToQueue(
        QueuedCommand $command,
    ): Awaitable<string> {
        if ($this->shouldFakeJob($command)) {
            $this->commands = self::record($this->commands, $command);
            return '';
        }
        return await $this->dispatcher()->dispatchToQueue($command);
    }

    public async function dispatchAfterResponse<T>(
        Command<T> $command,
    ): Awaitable<void> {
        if ($this->shouldFakeJob($command)) {
            $this->commandsAfterResponse =
                self::record($this->commandsAfterResponse, $command);
            return;
        }
        await $this->dispatcher()->dispatchAfterResponse($command);
    }

    public async function bulk(
        Traversable<Command<mixed>> $jobs,
    ): Awaitable<void> {
        foreach ($jobs as $job)
            await $this->dispatch($job);
    }

    public function chain(vec<Chainable> $jobs = vec[]): PendingChain {
        return new PendingChainFake($this, C\first($jobs), Vec\drop($jobs, 1));
    }

    public function findBatch(string $batchId): Awaitable<?Batch> {
        return $this->batchRepository->find($batchId);
    }

    public function batch(vec<BatchJob> $jobs): PendingBatch {
        return new PendingBatchFake($this, $jobs);
    }

    // Dispatch an empty batch for testing.
    public function dispatchFakeBatch(string $name = ''): Awaitable<Batch> {
        return (new PendingBatchFake($this, vec[]))->name($name)->dispatch();
    }

    // Record the fake pending batch dispatch.
    public function recordPendingBatch(
        PendingBatchFake $pendingBatch,
    ): Awaitable<Batch> {
        $this->batches[] = $pendingBatch;
        return $this->batchRepository->store($pendingBatch);
    }

    // Laravel's fake forwards these to the dispatcher.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withDispatchingAfterResponses(): this {
        $dispatcher = $this->dispatcher;
        if ($dispatcher is \Illuminate\Bus\Dispatcher)
            $dispatcher->withDispatchingAfterResponses();
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutDispatchingAfterResponses(): this {
        $dispatcher = $this->dispatcher;
        if ($dispatcher is \Illuminate\Bus\Dispatcher)
            $dispatcher->withoutDispatchingAfterResponses();
        return $this;
    }

    // The batches that have been dispatched.
    public function dispatchedBatches(): vec<PendingBatchFake> {
        return $this->batches;
    }

    // The recorded commands with the command added under its name.
    private static function record(
        dict<string, vec<mixed>> $commands,
        mixed $command,
    ): dict<string, vec<mixed>> {
        $name = self::name($command);
        $commands[$name] ??= vec[];
        $commands[$name][] = $command;
        return $commands;
    }

    protected function shouldFakeJob(mixed $command): bool {
        $name = self::name($command);
        if (C\contains($this->jobsToDispatch, $name)) return false;
        return C\is_empty($this->jobsToFake) ||
            C\contains($this->jobsToFake, $name);
    }

    private function dispatcher(): QueueingDispatcher {
        $dispatcher = $this->dispatcher;
        if ($dispatcher is null)
            throw new \LogicException(
                'The bus fake has no dispatcher to send unfaked commands to.',
            );
        return $dispatcher;
    }

    private static function name(mixed $command): string {
        return $command is QueuedCommand ? $command->entry['name'] : 'Closure';
    }

    private static function matching(
        vec<mixed> $commands,
        ?BusCommandFilter $callback,
    ): vec<mixed> {
        return $callback is null ? $commands : Vec\filter($commands, $callback);
    }

    private static function chainMatches(
        QueuedCommand $job,
        vec<ExpectedChainLink> $expected,
    ): bool {
        if (C\count($job->chained) !== C\count($expected)) return false;
        foreach ($expected as $index => $want) {
            $link = QueuedCommand::unserialize($job->chained[$index]);
            if ($want is string) {
                if ($link->entry['name'] !== $want) return false;
            } else if (
                $link->entry['name'] !== ChainedBatch::JOB ||
                !$want->test(
                    ChainedBatch::fromQueuedCommand($link)->toPendingBatch(),
                )
            ) {
                return false;
            }
        }
        return true;
    }

    private static function times(int $count): string {
        return $count.' '.($count === 1 ? 'time' : 'times');
    }
}
