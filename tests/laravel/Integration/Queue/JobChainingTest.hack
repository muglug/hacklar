namespace Hacklar\Test\Laravel\Integration\Queue;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Bus\BatchCallbacks;
use type Hacklar\{JobQueue, QueuedCommand};
use type Illuminate\Queue\Jobs\Job;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Bus\{
    BatchFactory,
    BatchRepository,
    DatabaseBatchRepository,
    Dispatcher,
};
use type Illuminate\Container\Container;
use type Illuminate\Foundation\Bus\{PendingChain, PendingDispatch};
use type Illuminate\Support\Facades\{Bus, Facade};

/**
 * Port of laravel/framework
 * tests/Integration/Queue/JobChainingTest.php.
 *
 * Each test runs a database queue over the example migrations in an
 * in-memory SQLite database, with a DatabaseBatchRepository and the bus
 * bound on the global container as Laravel's application binds them. The
 * job classes are registered job names whose payload is the job's ID (and,
 * for the batched job, how many jobs it adds to its batch); the catch
 * closures are names registered with HackCompat\Bus\BatchCallbacks.
 * runQueueWorkerCommand(['--stop-when-empty' => true]) becomes working the
 * queue until it is empty; a job that calls $this->fail() throws
 * \Illuminate\Queue\ManuallyFailedException, which the worker reports and the loop passes over. The
 * expected orders are those Laravel gives for its non-sync drivers, with
 * one difference: Laravel's database queue claims jobs in auto-increment
 * order, while this database queue claims jobs that became available in
 * the same second in random-ID order. So jobs that are queued together (a
 * batch's jobs, and the jobs they add or chain) are compared as a set
 * (assertRuns), with the chained jobs inside a batch checked for order;
 * in testChainBatchChainBatch the nested batch's jobs may run among
 * the outer batch's later jobs or after c3, so only c3 following the
 * outer batch's own jobs is checked.
 *
 * The chain cases dispatch bus commands through PendingDispatch (Laravel's
 * Job::dispatch()->chain()), PendingChain (withChain()), the Bus facade
 * and the dispatcher, where Laravel also pushes a job object onto the
 * Queue facade; testJobsCanBeChainedViaQueue dispatches the chained command
 * on the bus. The ran flags become the recorded job IDs. The config cases
 * check the queue each job ran on (Laravel's sync1/sync2 connections are
 * not configured here, so only the queue is checked), and a job with no
 * queue runs on "default" where Laravel's job property stays null. The
 * releasing job releases itself for 30 seconds, as Laravel's does, so the
 * chain does not continue (it allows two tries, since this queue fails a
 * job that releases itself on its last try). testChainJobsCanBePrepended/Appended check the
 * order of the recorded IDs where Laravel compares run timestamps.
 *
 * Left out: testJobsCanBeChainedOnSuccessUsingBusFacadeAsArguments
 * (variadic func_get_args form; Bus::dispatchChain takes a vec),
 * testJobsCanBeChainedOnSuccessUsingHelper (no global dispatch() helper
 * for bus commands), the falsy-removal cases (testChainJobRemovesFalsy,
 * testChainRemovesFalsy, testChainAppendRemovesFalsy and
 * testChainPrependRemovesFalsy: a vec<Chainable> cannot hold null, '', 0
 * or []) and the sync-driver orderings. testChainConditionable and
 * testBatchConditionable build the chain and batch on the bound bus, as
 * Bus::chain() and Bus::batch() do.
 */
final class JobChainingTest extends TestCase {
    public static vec<string> $results = vec[];
    public static vec<string> $failures = vec[];

    private ?JobQueue $queue = null;

    <<__Override>>
    protected function setUp(): void {
        self::$results = vec[];
        self::$failures = vec[];
        BatchCallbacks::register('JobChainingTest@batchFailed', async (
            $_,
            $_,
        ) ==> {
            self::$failures[] = 'batch failed';
        });
        BatchCallbacks::registerChainCatch(
            'JobChainingTest@chainFailed',
            async $_ ==> {
                self::$failures[] = 'chain failed';
            },
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        Bus::clearResolvedInstance();
        Facade::setFacadeApplication(null);
        Container::setInstance(null);
        BatchCallbacks::flush();
    }

    public async function testJobsCanBeChainedOnSuccess(): Awaitable<void> {
        await $this->bus();
        await (new ChainingTestJob('first'))
            ->dispatch()
            ->chain(vec[self::named('second')])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertEquals(vec['first', 'second'], self::$results);
    }

    public async function testJobsCanBeChainedOnSuccessUsingPendingChain(
    ): Awaitable<void> {
        await $this->bus();
        await (new ChainingTestJob('first'))
            ->withChain(vec[self::named('second')])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertEquals(vec['first', 'second'], self::$results);
    }

    public async function testJobsCanBeChainedOnSuccessUsingBusFacade(
    ): Awaitable<void> {
        await $this->bus();
        await Bus::dispatchChain(
            vec[self::named('first'), self::named('second')],
        );

        await $this->runQueueWorker();

        self::assertEquals(vec['first', 'second'], self::$results);
    }

    public async function testJobsChainedOnExplicitDelete(): Awaitable<void> {
        await $this->bus();
        await (new PendingDispatch(self::job('chaining.deleting', 'deleting')))
            ->chain(vec[self::named('second')])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertEquals(vec['deleting', 'second'], self::$results);
    }

    public async function testJobsCanBeChainedOnSuccessWithSeveralJobs(
    ): Awaitable<void> {
        await $this->bus();
        await (new ChainingTestJob('first'))
            ->dispatch()
            ->chain(vec[self::named('second'), self::named('third')])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertEquals(vec['first', 'second', 'third'], self::$results);
    }

    public async function testJobsCanBeChainedViaQueue(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->dispatch(
            self::named('first')->chain(vec[self::named('second')]),
        );

        await $this->runQueueWorker();

        self::assertEquals(vec['first', 'second'], self::$results);
    }

    public async function testSecondJobIsNotFiredIfFirstFailed(
    ): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->dispatch(
            self::job('chaining.failing', 'failing')
                ->chain(vec[self::named('second')]),
        );

        await $this->runQueueWorker();

        self::assertEquals(vec[], self::$results);
    }

    public async function testSecondJobIsNotFiredIfFirstReleased(
    ): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->dispatch(
            self::job('chaining.releasing', 'releasing')
                ->chain(vec[self::named('second')]),
        );

        await $this->runQueueWorker();

        self::assertEquals(vec['releasing'], self::$results);
    }

    public async function testThirdJobIsNotFiredIfSecondFails(
    ): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->dispatch(
            self::named('first')->chain(vec[
                self::job('chaining.failing', 'failing'),
                self::named('third'),
            ]),
        );

        await $this->runQueueWorker();

        self::assertEquals(vec['first'], self::$results);
    }

    public async function testCatchCallbackIsCalledOnFailure(
    ): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::named('first'),
            self::job('chaining.failing', 'failing'),
            self::named('second'),
        ])
            ->catch('JobChainingTest@chainFailed')
            ->dispatch();

        await $this->runQueueWorker();

        self::assertEquals(vec['first'], self::$results);
        self::assertEquals(vec['chain failed'], self::$failures);
    }

    public async function testChainJobsUseSameConfig(): Awaitable<void> {
        await $this->bus();
        await (new PendingDispatch(self::job('chaining.queue', 'first')))
            ->allOnQueue('some_queue')
            ->chain(vec[
                self::job('chaining.queue', 'second'),
                self::job('chaining.queue', 'third'),
            ])
            ->dispatch();

        await $this->runQueueWorkers(vec['some_queue']);

        self::assertEquals(
            vec['first@some_queue', 'second@some_queue', 'third@some_queue'],
            self::$results,
        );
    }

    public async function testChainJobsUseOwnConfig(): Awaitable<void> {
        await $this->bus();
        await (new PendingDispatch(self::job('chaining.queue', 'first')))
            ->allOnQueue('some_queue')
            ->chain(vec[
                self::job('chaining.queue', 'second')->onQueue('another_queue'),
                self::job('chaining.queue', 'third'),
            ])
            ->dispatch();

        await $this->runQueueWorkers(vec['some_queue', 'another_queue']);

        self::assertEquals(
            vec['first@some_queue', 'second@another_queue', 'third@some_queue'],
            self::$results,
        );
    }

    public async function testChainJobsUseDefaultConfig(): Awaitable<void> {
        await $this->bus();
        await (new PendingDispatch(self::job('chaining.queue', 'first')))
            ->onQueue('some_queue')
            ->chain(vec[
                self::job('chaining.queue', 'second')->onQueue('another_queue'),
                self::job('chaining.queue', 'third'),
            ])
            ->dispatch();

        await $this->runQueueWorkers(
            vec['some_queue', 'another_queue', 'default'],
        );

        self::assertEquals(
            vec['first@some_queue', 'second@another_queue', 'third@default'],
            self::$results,
        );
    }

    public async function testChainJobsCanBePrepended(): Awaitable<void> {
        await $this->bus();
        await (
            new PendingChain(
                self::job('chaining.prepend', 'prepending'),
                vec[self::named('existing')],
            )
        )
            ->dispatch();

        await $this->runQueueWorker();

        self::assertEquals(
            vec['prepending', 'added', 'existing'],
            self::$results,
        );
    }

    public async function testChainJobsCanBePrependedWithoutExistingChain(
    ): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->dispatch(self::job('chaining.prepend', 'prepending'));

        await $this->runQueueWorker();

        self::assertEquals(vec['prepending', 'added'], self::$results);
    }

    public async function testChainJobsCanBeAppended(): Awaitable<void> {
        await $this->bus();
        await (
            new PendingChain(
                self::job('chaining.append', 'appending'),
                vec[self::named('existing')],
            )
        )
            ->dispatch();

        await $this->runQueueWorker();

        self::assertEquals(
            vec['appending', 'existing', 'added'],
            self::$results,
        );
    }

    public async function testChainJobsCanBeAppendedWithoutExistingChain(
    ): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->dispatch(self::job('chaining.append', 'appending'));

        await $this->runQueueWorker();

        self::assertEquals(vec['appending', 'added'], self::$results);
    }

    public async function testChainCanBeAppended(): Awaitable<void> {
        $bus = await $this->bus();
        $first = self::named('j1');
        $second = self::named('j2');
        $third = self::named('j3');
        $chain = $bus->chain();
        $chain->append($first);
        $chain->append($second);
        $chain->append($third);

        self::assertSame($first, $chain->job);
        self::assertSame(vec[$second, $third], $chain->chain);
    }

    public async function testChainCanBeAppendedWithInitialJob(
    ): Awaitable<void> {
        $bus = await $this->bus();
        $first = self::named('j1');
        $second = self::named('j2');
        $third = self::named('j3');
        $chain = $bus->chain(vec[$first]);
        $chain->append(vec[$second, $third]);

        self::assertSame($first, $chain->job);
        self::assertSame(vec[$second, $third], $chain->chain);
    }

    public async function testChainCanBePrepended(): Awaitable<void> {
        $bus = await $this->bus();
        $first = self::named('j1');
        $second = self::named('j2');
        $third = self::named('j3');
        $chain = $bus->chain();
        $chain->prepend($first);
        $chain->prepend($second);
        $chain->prepend($third);

        self::assertSame($third, $chain->job);
        self::assertSame(vec[$second, $first], $chain->chain);
    }

    public async function testChainCanBePrependedWithInitialJob(
    ): Awaitable<void> {
        $bus = await $this->bus();
        $first = self::named('j4');
        $second = self::named('j1');
        $third = self::named('j2');
        $fourth = self::named('j3');
        $chain = $bus->chain(vec[$first]);
        $chain->prepend(vec[$second, $third, $fourth]);

        self::assertSame($second, $chain->job);
        self::assertSame(vec[$third, $fourth, $first], $chain->chain);
    }

    public async function testJobsAreChainedWhenDispatchIfIsTrue(
    ): Awaitable<void> {
        await $this->bus();
        await (new ChainingTestJob('first'))
            ->withChain(vec[self::named('second')])
            ->dispatchIf(true);

        await $this->runQueueWorker();

        self::assertEquals(vec['first', 'second'], self::$results);
    }

    public async function testJobsAreNotChainedWhenDispatchIfIsFalse(
    ): Awaitable<void> {
        await $this->bus();
        await (new ChainingTestJob('first'))
            ->withChain(vec[self::named('second')])
            ->dispatchIf(false);

        await $this->runQueueWorker();

        self::assertEquals(vec[], self::$results);
    }

    public async function testJobsAreChainedWhenDispatchUnlessIsFalse(
    ): Awaitable<void> {
        await $this->bus();
        await (new ChainingTestJob('first'))
            ->withChain(vec[self::named('second')])
            ->dispatchUnless(false);

        await $this->runQueueWorker();

        self::assertEquals(vec['first', 'second'], self::$results);
    }

    public async function testJobsAreNotChainedWhenDispatchUnlessIsTrue(
    ): Awaitable<void> {
        await $this->bus();
        await (new ChainingTestJob('first'))
            ->withChain(vec[self::named('second')])
            ->dispatchUnless(true);

        await $this->runQueueWorker();

        self::assertEquals(vec[], self::$results);
    }

    public async function testChainJobsCanBePrependedBatch(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::job('chaining.prepend-batch', 'j1'),
            self::named('j2'),
        ])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertRuns(vec[vec['j1'], vec['b1', 'b2'], vec['j2']]);
    }

    public async function testChainJobsCanBeAppendedBatch(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::job('chaining.append-batch', 'j1'),
            self::named('j2'),
        ])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertRuns(vec[vec['j1'], vec['j2'], vec['b1', 'b2']]);
    }

    public async function testBatchCanBeAddedToChain(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::named('c1'),
            self::named('c2'),
            $bus->batch(vec[
                self::batched('b1'),
                self::batched('b2'),
                self::batched('b3'),
                self::batched('b4'),
            ]),
            self::named('c3'),
        ])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertRuns(
            vec[vec['c1'], vec['c2'], vec['b1', 'b2', 'b3', 'b4'], vec['c3']],
        );
    }

    public async function testBatchInChainUsesCorrectQueue(): Awaitable<void> {
        $bus = await $this->bus();
        $otherQueue = 'other';
        await $bus->chain(vec[
            self::named('c1')->onQueue($otherQueue),
            self::named('c2')->onQueue($otherQueue),
            $bus->batch(vec[
                self::batched('b1'),
                self::batched('b2'),
                self::batched('b3'),
                self::batched('b4'),
            ])
                ->onQueue($otherQueue),
            self::named('c3')->onQueue($otherQueue),
        ])
            ->dispatch();

        await $this->runQueueWorker($otherQueue);

        self::assertRuns(
            vec[vec['c1'], vec['c2'], vec['b1', 'b2', 'b3', 'b4'], vec['c3']],
        );
    }

    public async function testDynamicBatchCanBeAddedToChain(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::named('c1'),
            self::named('c2'),
            $bus->batch(vec[
                self::batched('b1'),
                self::batched('b2', 4),
                self::batched('b3'),
                self::batched('b4'),
            ]),
            self::named('c3'),
        ])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertRuns(vec[
            vec['c1'],
            vec['c2'],
            vec['b1', 'b2', 'b3', 'b4', 'b2-0', 'b2-1', 'b2-2', 'b2-3'],
            vec['c3'],
        ]);
        self::assertBefore('b2', vec['b2-0', 'b2-1', 'b2-2', 'b2-3']);

        self::assertCount(11, self::$results);
    }

    public async function testChainBatchChain(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::named('c1'),
            self::named('c2'),
            $bus->batch(vec[
                vec[self::named('bc1'), self::named('bc2')],
                self::batched('b1'),
                self::batched('b2', 4),
                self::batched('b3'),
                self::batched('b4'),
            ]),
            self::named('c3'),
        ])
            ->dispatch();

        await $this->runQueueWorker();

        self::assertRuns(vec[
            vec['c1'],
            vec['c2'],
            vec[
                'bc1',
                'b1',
                'b2',
                'b3',
                'b4',
                'bc2',
                'b2-0',
                'b2-1',
                'b2-2',
                'b2-3',
            ],
            vec['c3'],
        ]);
        self::assertBefore('bc1', vec['bc2']);
        self::assertBefore('b2', vec['b2-0', 'b2-1', 'b2-2', 'b2-3']);

        self::assertCount(13, self::$results);
    }

    public async function testChainBatchChainBatch(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::named('c1'),
            self::named('c2'),
            $bus->batch(vec[
                vec[
                    self::named('bc1'),
                    self::named('bc2'),
                    $bus->batch(
                        vec[self::batched('bb1'), self::batched('bb2')],
                    ),
                ],
                self::batched('b1'),
                self::batched('b2', 4),
                self::batched('b3'),
                self::batched('b4'),
            ]),
            self::named('c3'),
        ])
            ->dispatch();

        await $this->runQueueWorker();

        // The ChainedBatch job queues bb1 and bb2 while the outer batch is
        // still running and finishes before them, so they may run among the
        // outer batch's later jobs or after c3, which follows the outer
        // batch's own jobs.
        $outer = vec[
            'bc1',
            'b1',
            'b2',
            'b3',
            'b4',
            'bc2',
            'b2-0',
            'b2-1',
            'b2-2',
            'b2-3',
        ];
        self::assertRuns(vec[
            vec['c1'],
            vec['c2'],
            Vec\concat($outer, vec['bb1', 'bb2', 'c3']),
        ]);
        foreach ($outer as $job)
            self::assertBefore($job, vec['c3']);
        self::assertBefore('bc1', vec['bc2']);
        self::assertBefore('bc2', vec['bb1', 'bb2']);
        self::assertBefore('b2', vec['b2-0', 'b2-1', 'b2-2', 'b2-3']);

        self::assertCount(15, self::$results);
    }

    public async function testBatchCatchCallbacks(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::named('c1'),
            self::named('c2'),
            $bus->batch(vec[self::job('chaining.failing', 'fb1')])
                ->catch('JobChainingTest@batchFailed'),
            self::named('c3'),
        ])
            ->catch('JobChainingTest@chainFailed')
            ->dispatch();

        await $this->runQueueWorker();

        self::assertEquals(vec['c1', 'c2'], self::$results);
        self::assertEquals(
            vec['batch failed', 'chain failed'],
            self::$failures,
        );
    }

    public async function testChainBatchFailureAllowed(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::named('c1'),
            self::named('c2'),
            $bus->batch(vec[
                self::batched('b1'),
                self::job('chaining.failing', 'b2'),
                self::batched('b3'),
            ])
                ->allowFailures()
                ->catch('JobChainingTest@batchFailed'),
            self::named('c3'),
        ])
            ->catch('JobChainingTest@chainFailed')
            ->dispatch();

        await $this->runQueueWorker();

        self::assertRuns(vec[vec['c1'], vec['c2'], vec['b1', 'b3'], vec['c3']]);
        // Only the batch failed, but the chain should keep going since the batch allows failures
        self::assertEquals(vec['batch failed'], self::$failures);
    }

    public async function testChainBatchFailureNotAllowed(): Awaitable<void> {
        $bus = await $this->bus();
        await $bus->chain(vec[
            self::named('c1'),
            self::named('c2'),
            $bus->batch(vec[
                self::batched('b1'),
                self::job('chaining.failing', 'b2'),
                self::batched('b3'),
            ])
                ->allowFailures(false)
                ->catch('JobChainingTest@batchFailed'),
            self::named('c3'),
        ])
            ->catch('JobChainingTest@chainFailed')
            ->dispatch();

        await $this->runQueueWorker();

        self::assertRuns(vec[vec['c1'], vec['c2'], vec['b1', 'b3']]);
        self::assertEquals(
            vec['batch failed', 'chain failed'],
            self::$failures,
        );
    }

    public async function testChainConditionable(): Awaitable<void> {
        $bus = await $this->bus();
        $chain = $bus->chain(vec[])
            ->onConnection('sync1')
            ->when(true, ($chain, $_) ==> $chain->onConnection('sync2'));

        self::assertSame('sync2', $chain->connection);

        $chain = $bus->chain(vec[])
            ->onConnection('sync1')
            ->when(false, ($chain, $_) ==> $chain->onConnection('sync2'));

        self::assertSame('sync1', $chain->connection);
    }

    public async function testBatchConditionable(): Awaitable<void> {
        $bus = await $this->bus();
        $batch = $bus->batch(vec[])
            ->onConnection('sync1')
            ->when(true, ($batch, $_) ==> $batch->onConnection('sync2'));

        self::assertSame('sync2', $batch->connection());

        $batch = $bus->batch(vec[])
            ->onConnection('sync1')
            ->when(false, ($batch, $_) ==> $batch->onConnection('sync2'));

        self::assertSame('sync1', $batch->connection());
    }

    // The results run the segments in order, each segment's jobs in any
    // order.
    private static function assertRuns(vec<vec<string>> $segments): void {
        self::assertCount(C\count(Vec\flatten($segments)), self::$results);
        $offset = 0;
        foreach ($segments as $segment) {
            $count = C\count($segment);
            self::assertEquals(
                Vec\sort($segment),
                Vec\sort(Vec\slice(self::$results, $offset, $count)),
            );
            $offset += $count;
        }
    }

    // The job ran before each of the later jobs.
    private static function assertBefore(
        string $job,
        vec<string> $later,
    ): void {
        $position = C\find_key(self::$results, $result ==> $result === $job);
        foreach ($later as $next) {
            $after = C\find_key(self::$results, $result ==> $result === $next);
            self::assertTrue(
                $position is nonnull && $after is nonnull && $position < $after,
            );
        }
    }

    // The bus over a fresh database queue, with the batch repository and the
    // bus bound on the global container.
    private async function bus(): Awaitable<Dispatcher> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        $queue = new JobQueue($db);
        $this->queue = $queue;
        $container = new Container();
        Container::setInstance($container);
        $bus = new Dispatcher($queue->resolver(), null, $container);
        $container->instance<BatchRepository>(new DatabaseBatchRepository(
            new BatchFactory($queue->resolver()),
            $db,
            'job_batches',
        ));
        $container->instance<\Illuminate\Contracts\Bus\Dispatcher>($bus);
        $container->instance<Dispatcher>($bus);
        Facade::setFacadeApplication($container);
        $record = async (Job $_, string $id) ==> {
            self::$results[] = $id;
        };
        $queue->manage('chaining.named', $record, $_ ==> shape('tries' => 1));
        $queue->manage(
            'chaining.deleting',
            async ($attempt, $id) ==> {
                $attempt->delete();
                self::$results[] = $id;
            },
            $_ ==> shape('tries' => 1),
        );
        $queue->manage(
            'chaining.releasing',
            async ($attempt, $id) ==> {
                $attempt->release(30);
                self::$results[] = $id;
            },
            $_ ==> shape('tries' => 2),
        );
        $queue->manage(
            'chaining.queue',
            async ($attempt, $id) ==> {
                self::$results[] = $id.'@'.$attempt->getQueue();
            },
            $_ ==> shape('tries' => 1),
        );
        $queue->manage(
            'chaining.prepend',
            async ($attempt, $id) ==> {
                $attempt->prependToChain(self::named('added'));
                self::$results[] = $id;
            },
            $_ ==> shape('tries' => 1),
        );
        $queue->manage(
            'chaining.append',
            async ($attempt, $id) ==> {
                $attempt->appendToChain(self::named('added'));
                self::$results[] = $id;
            },
            $_ ==> shape('tries' => 1),
        );
        $queue->manage(
            'chaining.batched',
            async ($attempt, $payload) ==> {
                list($id, $times) = Str\split($payload, ':')
                    as (string, string);
                $batch = (await $attempt->batch()) as nonnull;
                for ($i = 0; $i < (int)$times; $i++)
                    await $batch->add(vec[self::batched($id.'-'.(string)$i)]);
                self::$results[] = $id;
            },
            $_ ==> shape('tries' => 1),
        );
        $queue->manage(
            'chaining.failing',
            async ($_, $_) ==> {
                throw new \Illuminate\Queue\ManuallyFailedException(
                    'Failing batched job',
                );
            },
            $_ ==> shape('tries' => 1),
        );
        $queue->manage(
            'chaining.prepend-batch',
            async ($attempt, $id) ==> {
                $attempt->prependToChain(
                    $bus->batch(vec[self::named('b1'), self::named('b2')]),
                );
                self::$results[] = $id;
            },
            $_ ==> shape('tries' => 1),
        );
        $queue->manage(
            'chaining.append-batch',
            async ($attempt, $id) ==> {
                $attempt->appendToChain(
                    $bus->batch(vec[self::named('b1'), self::named('b2')]),
                );
                self::$results[] = $id;
            },
            $_ ==> shape('tries' => 1),
        );
        return $bus;
    }

    // Laravel's queue:work --stop-when-empty: work until no job is ready.
    private async function runQueueWorker(
        ?string $lane = null,
    ): Awaitable<void> {
        $queue = $this->queue as nonnull;
        $worker = $lane is null ? $queue : $queue->forRoute('database', $lane);
        while (true) {
            try {
                if (!await $worker->workOne()) return;
            } catch (\Illuminate\Queue\ManuallyFailedException $_) {
            }
        }
    }

    // queue:work over several queues, until none has a job ready.
    private async function runQueueWorkers(
        vec<string> $lanes,
    ): Awaitable<void> {
        $queue = $this->queue as nonnull;
        $worked = true;
        while ($worked) {
            $worked = false;
            foreach ($lanes as $lane) {
                try {
                    if (await $queue->forRoute('database', $lane)->workOne())
                        $worked = true;
                } catch (\Illuminate\Queue\ManuallyFailedException $_) {
                    $worked = true;
                }
            }
        }
    }

    private static function job(string $name, string $payload): QueuedCommand {
        return new QueuedCommand(shape('name' => $name, 'payload' => $payload));
    }

    private static function named(string $id): QueuedCommand {
        return self::job('chaining.named', $id);
    }

    private static function batched(string $id, int $times = 0): QueuedCommand {
        return self::job('chaining.batched', $id.':'.(string)$times);
    }
}

// A Dispatchable job: Laravel's JobChainingTestFirstJob, sent as the
// recording job named by its ID.
final class ChainingTestJob {
    use \Illuminate\Foundation\Bus\Dispatchable;

    public function __construct(private string $id) {}

    public function toQueuedCommand(): QueuedCommand {
        return new QueuedCommand(
            shape('name' => 'chaining.named', 'payload' => $this->id),
        );
    }
}

<<__EntryPoint>>
async function laravel_job_chaining_test(): Awaitable<void> {
    await (new JobChainingTest())->run();
}
