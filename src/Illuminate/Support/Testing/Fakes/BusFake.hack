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

// An entry of assertChained(): a job name, a truth test for a batch, or
// the command itself, compared by its serialized form.
case type ExpectedChainLink = string | ChainedBatchTruthTest | QueuedCommand;

// A job except() lets through: a job name, or a truth test.
case type BusExceptedCommand = string | BusCommandFilter;

// What assertBatched() takes: a truth test, or the jobs to compare.
case type ExpectedBatch = (function(PendingBatchFake): bool)
| vec<ExpectedBatchJob>;

/**
 * Laravel's bus fake. Commands are named by their job name (QueuedCommand's
 * entry name), where Laravel uses class names; closures are named
 * 'Closure', as get_class() names them in Laravel. Which commands are faked
 * is chosen by name (Laravel also takes closures). A faked dispatchNow()
 * still runs its closure, since it has to return the closure's result.
 * serializeAndRestore() round-trips a queued command through its JSON.
 * pipeThrough(), map() and the command handler lookups belong to Laravel's
 * handler mapping (command class to handler class), which Hack's
 * dispatcher does not have, as a Hack command is its own closure or a
 * registered job; they are not ported. Chain entries take a typed
 * QueuedCommand where Laravel takes a closure typed by its parameter
 * (closure reflection), and property arrays are not taken. Failed
 * assertions throw invariant violations.
 */
final class BusFake implements QueueingDispatcher, Fake {
    protected vec<BusExceptedCommand> $jobsToDispatch = vec[];

    // Indicates if commands should be serialized and restored when pushed
    // to the Bus.
    protected bool $serializeAndRestore = false;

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
    public function except(BusExceptedCommand ...$jobsToDispatch): this {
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

    // Laravel picks the command from a closure's parameter type; here the
    // filter follows the count.
    public function assertDispatchedTimes(
        string $command,
        int $times = 1,
        ?BusCommandFilter $callback = null,
    ): void {
        $count = C\count($this->dispatched($command, $callback)) +
            C\count($this->dispatchedAfterResponse($command, $callback)) +
            C\count($this->dispatchedSync($command, $callback));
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

    // Laravel picks the command from a closure's parameter type; here the
    // filter follows the count.
    public function assertDispatchedSyncTimes(
        string $command,
        int $times = 1,
        ?BusCommandFilter $callback = null,
    ): void {
        $count = C\count($this->dispatchedSync($command, $callback));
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

    // Laravel picks the command from a closure's parameter type; here the
    // filter follows the count.
    public function assertDispatchedAfterResponseTimes(
        string $command,
        int $times = 1,
        ?BusCommandFilter $callback = null,
    ): void {
        $count = C\count($this->dispatchedAfterResponse($command, $callback));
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
     * Assert a chain was dispatched: the first entry names (or is) the
     * dispatched job, the rest name or are the jobs chained onto it, or
     * test a chained batch.
     */
    public function assertChained(vec<ExpectedChainLink> $expectedChain): void {
        $first = C\firstx($expectedChain);
        $rest = Vec\drop($expectedChain, 1);
        $callback = null;
        if ($first is string) {
            $command = $first;
        } else if ($first is ChainedBatchTruthTest) {
            $command = ChainedBatch::JOB;
            $callback = $job ==> $job is QueuedCommand &&
                $first->test(
                    ChainedBatch::fromQueuedCommand($job)->toPendingBatch(),
                );
        } else {
            $command = $first->entry['name'];
            $expected = $first->serialize();
            $callback = $job ==> $job is QueuedCommand &&
                $this->resetChainPropertiesToDefaults($job)->serialize() ===
                    $expected;
        }
        invariant(
            !C\is_empty($this->dispatched($command, $callback)),
            '%s',
            'The expected ['.$command.'] job was not dispatched.',
        );
        $this->assertDispatchedWithChainOfObjects($command, $rest, $callback);
    }

    // Assert if a job was dispatched with the given chain, matched by
    // name, truth test or serialized command.
    protected function assertDispatchedWithChainOfObjects(
        string $command,
        vec<ExpectedChainLink> $expectedChain,
        ?BusCommandFilter $callback,
    ): void {
        invariant(
            C\any(
                $this->dispatched($command, $callback),
                $job ==> $job is QueuedCommand
                    ? self::chainMatches($job, $expectedChain)
                    : C\is_empty($expectedChain),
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
            !C\is_empty($this->dispatched($command, $callback)),
            '%s',
            'The expected ['.$command.'] job was not dispatched.',
        );
        $this->assertDispatchedWithChainOfObjects($command, vec[], $callback);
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
            $this->commands = $this->record($this->commands, $command);
            return shape();
        }
        return await $this->dispatcher()->dispatch($command);
    }

    public async function dispatchSync<T>(
        Command<T> $command,
        ?Transaction $transaction = null,
    ): Awaitable<?T> {
        if ($this->shouldFakeJob($command)) {
            $this->commandsSync = $this->record($this->commandsSync, $command);
            return null;
        }
        return await $this->dispatcher()->dispatchSync($command, $transaction);
    }

    public async function dispatchNow<T>(
        (function(): Awaitable<T>) $command,
    ): Awaitable<T> {
        if ($this->shouldFakeJob($command)) {
            $this->commands = $this->record($this->commands, $command);
            return await $command();
        }
        return await $this->dispatcher()->dispatchNow($command);
    }

    public async function dispatchToQueue(
        QueuedCommand $command,
    ): Awaitable<string> {
        if ($this->shouldFakeJob($command)) {
            $this->commands = $this->record($this->commands, $command);
            return '';
        }
        return await $this->dispatcher()->dispatchToQueue($command);
    }

    public async function dispatchAfterResponse<T>(
        Command<T> $command,
    ): Awaitable<void> {
        if ($this->shouldFakeJob($command)) {
            $this->commandsAfterResponse =
                $this->record($this->commandsAfterResponse, $command);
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

    // Set the pipes of the dispatcher unfaked commands are sent to.
    /* HAKANA_IGNORE[UnusedReturnValue] Fluent Laravel API. */
    public function pipeThrough(vec<\HackCompat\Bus\CommandPipe> $pipes): this {
        $this->dispatcher?->pipeThrough($pipes);
        return $this;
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

    // Specify if commands should be serialized and restored when being
    // batched.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function serializeAndRestore(
        bool $serializeAndRestore = true,
    ): this {
        $this->serializeAndRestore = $serializeAndRestore;
        return $this;
    }

    // Serialize and unserialize the command to simulate the queueing
    // process: a queued command round-trips through its JSON.
    protected function serializeAndRestoreCommand(
        QueuedCommand $command,
    ): QueuedCommand {
        return QueuedCommand::unserialize($command->serialize());
    }

    // Return the command representation that should be stored.
    protected function getCommandRepresentation(mixed $command): mixed {
        return $this->serializeAndRestore && $command is QueuedCommand
            ? $this->serializeAndRestoreCommand($command)
            : $command;
    }

    // Reset the chain properties to their default values on the job.
    protected function resetChainPropertiesToDefaults(
        QueuedCommand $job,
    ): QueuedCommand {
        $job = clone $job;
        $job->chainConnection = null;
        $job->chainQueue = null;
        $job->chainCatchCallbacks = null;
        $job->chained = vec[];
        return $job;
    }

    // The recorded commands with the command added under its name.
    private function record(
        dict<string, vec<mixed>> $commands,
        mixed $command,
    ): dict<string, vec<mixed>> {
        $name = self::name($command);
        $commands[$name] ??= vec[];
        $commands[$name][] = $this->getCommandRepresentation($command);
        return $commands;
    }

    // Determine if a command should be dispatched or not.
    protected function shouldDispatchCommand(mixed $command): bool {
        $name = self::name($command);
        return C\any(
            $this->jobsToDispatch,
            $job ==> $job is string ? $job === $name : $job($command),
        );
    }

    protected function shouldFakeJob(mixed $command): bool {
        if ($this->shouldDispatchCommand($command)) return false;
        return C\is_empty($this->jobsToFake) ||
            C\contains($this->jobsToFake, self::name($command));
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
            } else if ($want is QueuedCommand) {
                if ($want->serialize() !== $job->chained[$index]) return false;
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
