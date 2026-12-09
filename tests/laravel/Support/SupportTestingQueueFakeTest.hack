namespace Hacklar\Test\Laravel\Support;

use namespace HH\Lib\{C, Str, Vec};
use type Hacklar\{JobQueue, QueueDispatch, QueuedCommand};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Database\Connection;
use type Illuminate\Queue\CallQueuedClosure;
use type Illuminate\Queue\Jobs\InspectedJob;
use type Illuminate\Support\Testing\Fakes\QueueFake;

/**
 * Port of laravel/framework tests/Support/SupportTestingQueueFakeTest.php.
 *
 * The fake intercepts a JobQueue over an in-memory SQLite database, so a
 * job it does not fake lands in the queue table where Laravel's tests use
 * a recording queue. Jobs are named entries or Hacklar\QueuedCommands, so
 * the job stubs are job names and a chained job is a command with a chain;
 * callbacks take the dispatch, queue and data. A closure job is recorded
 * under its "queue.closure.<name>" job name and asked for as
 * CallQueuedClosure. Hack enum cases are their values, so the UnitEnum
 * cases pass the queue name.
 *
 * Left out:
 * - testAssertPushedWithClosure, testAssertNotPushedWithClosure and
 *   testAssertPushedOnWithClosure: the job is not read from a closure's
 *   parameter type (no closure reflection).
 * - testAssertPushedWithArrayOfProperties and
 *   testAssertPushedWithArrayOfPropertiesDoesNotMatchMissingOrMismatchedProperties:
 *   jobs have no properties to
 *   match.
 * - testBulkRespectsDelayAttribute: a command carries no class to read
 *   the Delay attribute from; testBulkRespectsRuntimeDelay is kept.
 * - testCallUndefinedMethodErrorHandling: no __call.
 * - testItCanSerializeAndRestoreJobs: a recorded job is already its
 *   serialized payload.
 * - testAssertChainUsingClassesOrObjectsArray, testAssertNoChain and
 *   testAssertChainErrorHandling: Queueable's chain assertions, covered
 *   by the Bus tests.
 */
final class SupportTestingQueueFakeTest extends TestCase {
    const string JOB = 'JobStub';
    const string OTHER = 'JobToFakeStub';
    const string CHAINED = 'JobWithChainStub';

    private async function fake(
        ?keyset<string> $jobsToFake = null,
    ): Awaitable<(QueueFake, JobQueue, Connection)> {
        $db = await \Illuminate\Database\Connectors\SQLiteConnector::open(
            ':memory:',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $queue = new JobQueue($db);
        foreach (vec[self::JOB, self::OTHER, self::CHAINED] as $name)
            $queue->register($name, async $_payload ==> {});
        return tuple(new QueueFake($queue, $jobsToFake), $queue, $db);
    }

    public async function testAssertPushed(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertPushed(self::JOB),
            'The expected [JobStub] job was not pushed.',
        );

        await $fake->push(self::JOB);

        $fake->assertPushed(self::JOB);
        await $db->close();
    }

    public async function testItCanAssertAgainstDataWithPush(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $data = new \HH\Lib\Ref<mixed>(null);
        await $fake->push(self::JOB, dict['foo' => 'bar'], 'redis');

        $fake->assertPushed(self::JOB, ($_job, $_queue, $jobData) ==> {
            $data->value = $jobData;
            return true;
        });

        self::assertSame(dict['foo' => 'bar'], $data->value);
        await $db->close();
    }

    public async function testAssertPushedWithIgnore(): Awaitable<void> {
        list($fake, $queue, $db) = await $this->fake(keyset[self::OTHER]);

        await $fake->push(self::JOB);
        await $fake->push(self::OTHER);

        self::assertSame(1, await $queue->size());
        $fake->assertNotPushed(self::JOB);
        $fake->assertPushed(self::OTHER);
        $fake->stopIntercepting();
        await $db->close();
    }

    public async function testQueueSize(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        self::assertSame(0, $fake->size());

        await $fake->push(self::JOB);

        self::assertSame(1, $fake->size());
        await $db->close();
    }

    public async function testQueueSizeAcceptsUnitEnums(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB, '', 'foo');

        self::assertSame(1, $fake->size('foo'));
        self::assertSame(0, $fake->size('bar'));
        await $db->close();
    }

    public async function testAssertNotPushed(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB);

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertNotPushed(self::JOB),
            'The unexpected [JobStub] job was pushed.',
        );
        await $db->close();
    }

    public async function testAssertPushedOn(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB, '', 'foo');

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertPushedOn('bar', self::JOB),
            'The expected [JobStub] job was not pushed.',
        );

        $fake->assertPushedOn('foo', self::JOB);
        await $db->close();
    }

    public async function testAssertPushedTimes(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB);
        await $fake->push(self::JOB);

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertPushed(self::JOB, 1),
            'The expected [JobStub] job was pushed 2 times instead of 1 time.',
        );

        $fake->assertPushed(self::JOB, 2);
        await $db->close();
    }

    public async function testAssertCount(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::closure());
        await $fake->push(self::JOB);
        await $fake->push(self::JOB);

        $fake->assertCount(3);
        await $db->close();
    }

    public async function testAssertNothingPushed(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->assertNothingPushed();

        await $fake->push(self::JOB);
        await $fake->push(self::closure());

        try {
            $fake->assertNothingPushed();
            self::fail('Expected the assertion to fail.');
        } catch (\HH\InvariantException $e) {
            self::assertStringContainsString(
                'The following jobs were pushed unexpectedly',
                $e->getMessage(),
            );
            self::assertStringContainsString(self::JOB, $e->getMessage());
            self::assertStringContainsString(self::closure(), $e->getMessage());
        }
        await $db->close();
    }

    public async function testAssertPushedUsingBulk(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->assertNothingPushed();

        await $fake->bulk(vec[self::JOB, self::JOB], null, 'foo');

        $fake->assertPushedOn('foo', self::JOB);
        $fake->assertPushed(self::JOB, 2);
        await $db->close();
    }

    public async function testBulkRespectsRuntimeDelay(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $job = (new QueuedCommand(shape('name' => self::JOB, 'payload' => '')))
            ->delay(30);

        await $fake->bulk(vec[$job], '', 'redis');

        self::assertSame(1, $fake->delayedSize('redis'));
        $fake->assertPushedOn('redis', self::JOB);
        await $db->close();
    }

    public async function testPushOnAndLaterOnAcceptUnitEnums(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->pushOn('foo', self::JOB);
        await $fake->laterOn('bar', 10, self::OTHER);

        $fake->assertPushedOn('foo', self::JOB);
        $fake->assertPushedOn('bar', self::OTHER);
        await $db->close();
    }

    public async function testAssertPushedWithChainUsingClassesOrObjectsArray(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::chained(vec[self::job()]));

        $fake->assertPushedWithChain(self::CHAINED, vec[self::JOB]);
        $fake->assertPushedWithChain(self::CHAINED, vec[self::job()]);
        await $db->close();
    }

    public async function testAssertPushedWithoutChain(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::chained(vec[]));

        $fake->assertPushedWithoutChain(self::CHAINED);
        await $db->close();
    }

    public async function testAssertPushedWithChainSameJobDifferentChains(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::chained(vec[self::job()]));
        await $fake->push(self::chained(vec[self::job(), self::job()]));

        $fake->assertPushedWithChain(self::CHAINED, vec[self::JOB]);
        $fake->assertPushedWithChain(self::CHAINED, vec[self::JOB, self::JOB]);
        await $db->close();
    }

    public async function testAssertPushedWithChainUsingCallback(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(
            self::chained(vec[self::job(), self::job()], 'first'),
        );
        await $fake->push(self::chained(vec[self::job()], 'second'));

        $second = (QueueDispatch $job, string $_queue, mixed $_data) ==>
            $job['payload'] === 'second';
        $fake->assertPushedWithChain(self::CHAINED, vec[self::JOB], $second);

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertPushedWithChain(
                self::CHAINED,
                vec[self::JOB, self::JOB],
                $second,
            ),
            'The expected chain was not pushed.',
        );
        await $db->close();
    }

    public async function testAssertPushedWithChainErrorHandling(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertPushedWithChain(self::CHAINED, vec[]),
            'The expected [JobWithChainStub] job was not pushed.',
        );

        await $fake->push(self::chained(vec[self::job()]));

        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertPushedWithChain(self::CHAINED, vec[]),
            'The expected chain can not be empty.',
        );
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertPushedWithChain(
                self::CHAINED,
                vec[self::job(), self::job()],
            ),
            'The expected chain was not pushed.',
        );
        self::assertThrows(
            \HH\InvariantException::class,
            () ==> $fake->assertPushedWithChain(
                self::CHAINED,
                vec[self::JOB, self::JOB],
            ),
            'The expected chain was not pushed.',
        );
        await $db->close();
    }

    public async function testAssertClosurePushed(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::closure());

        $fake->assertClosurePushed();
        $fake->assertPushed(nameof CallQueuedClosure);
        await $db->close();
    }

    public async function testAssertClosurePushedWithTimes(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::closure());
        await $fake->push(self::closure());

        $fake->assertClosurePushed(2);
        await $db->close();
    }

    public async function testAssertClosureNotPushed(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB);

        $fake->assertClosureNotPushed();
        await $db->close();
    }

    public async function testItDoesntFakeJobsPassedViaExcept(
    ): Awaitable<void> {
        list($fake, $queue, $db) = await $this->fake();
        $fake->except(vec[self::JOB]);

        await $fake->push(self::JOB);
        await $fake->push(self::OTHER);

        self::assertSame(1, await $queue->size());
        $fake->assertNotPushed(self::JOB);
        $fake->assertPushed(self::OTHER);
        $fake->stopIntercepting();
        await $db->close();
    }

    public async function testItCanInvokeCallbacksBeforeAndAfterPushingFakedJobs(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $steps = new \HH\Lib\Ref<vec<(string, string, mixed, ?string)>>(vec[]);
        foreach (vec['before', 'before again'] as $step)
            $fake->beforePushing(($job, $data, $queue) ==> {
                $steps->value[] = tuple($step, $job['name'], $data, $queue);
            });
        foreach (vec['after', 'after again'] as $step)
            $fake->afterPushing(($job, $data, $queue) ==> {
                $steps->value[] = tuple($step, $job['name'], $data, $queue);
            });

        await $fake->push(self::JOB, 'payload', 'redis');

        self::assertSame(
            vec[
                tuple('before', self::JOB, 'payload', 'redis'),
                tuple('before again', self::JOB, 'payload', 'redis'),
                tuple('after', self::JOB, 'payload', 'redis'),
                tuple('after again', self::JOB, 'payload', 'redis'),
            ],
            $steps->value,
        );
        await $db->close();
    }

    public async function testItCanInvokeCallbacksBeforeAndAfterPushingDispatchedJobs(
    ): Awaitable<void> {
        list($fake, $queue, $db) = await $this->fake();
        $steps = new \HH\Lib\Ref<vec<(string, string)>>(vec[]);
        $fake
            ->except(vec[self::JOB])
            ->beforePushing(($job, $_data, $_queue) ==> {
                $steps->value[] = tuple('before', $job['name']);
            })
            ->afterPushing(($job, $_data, $_queue) ==> {
                $steps->value[] = tuple('after', $job['name']);
            });

        await $fake->push(self::JOB, 'payload');

        self::assertSame(1, await $queue->size());
        self::assertSame(
            vec[tuple('before', self::JOB), tuple('after', self::JOB)],
            $steps->value,
        );
        $fake->stopIntercepting();
        await $db->close();
    }

    public async function testItCanFakePushedJobsWithClassAndPayload(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake(keyset['JobStub']);

        self::assertTrue($fake->shouldFakeJob('JobStub'));

        await $fake->push('JobStub', dict['job' => 'payload']);

        $fake->assertPushed('JobStub');
        $fake->assertPushed('JobStub', 1);
        $fake->assertPushed(
            'JobStub',
            ($_job, $_queue, $payload) ==>
                $payload === dict['job' => 'payload'],
        );
        $fake->stopIntercepting();
        await $db->close();
    }

    public async function testPendingJobs(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB, '', 'foo');
        await $fake->push(self::OTHER, '', 'bar');

        $pending = $fake->pendingJobs('foo');

        self::assertSame(1, $pending->count());
        $first = $pending->first() as InspectedJob;
        self::assertTrue($first->uuid is string);
        self::assertSame(self::JOB, $first->name);
        self::assertSame(0, $first->attempts);
        self::assertSame('foo', $first->queue);
        await $db->close();
    }

    public async function testAllPendingJobs(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB, '', 'foo');
        await $fake->push(self::OTHER, '', 'bar');

        $pending = $fake->allPendingJobs()->all();

        self::assertCount(2, $pending);
        self::assertCount(
            2,
            \HH\Lib\Keyset\map($pending, $job ==> (string)$job->uuid),
        );
        self::assertSame(
            vec[self::JOB, self::OTHER],
            Vec\map($pending, $job ==> $job->name),
        );
        await $db->close();
    }

    public async function testTotalSize(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB, '', 'foo');
        await $fake->later(10, self::OTHER, '', 'bar');
        $fake->reserve(self::OTHER, 'baz');

        self::assertSame(3, $fake->totalSize());
        self::assertSame(2, $fake->totalPendingSize());
        await $db->close();
    }

    public async function testDelayedJobs(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->later(10, self::JOB, '', 'foo');
        await $fake->later(10, self::OTHER, '', 'bar');

        $delayed = $fake->delayedJobs('foo');

        self::assertSame(1, $delayed->count());
        $first = $delayed->first() as InspectedJob;
        self::assertSame(self::JOB, $first->name);
        self::assertSame(0, $first->attempts);
        self::assertSame('foo', $first->queue);
        self::assertSame(2, $fake->allDelayedJobs()->count());
        self::assertSame(2, $fake->totalDelayedSize());
        self::assertSame(1, $fake->delayedSize('foo'));
        self::assertSame(1, $fake->delayedSize('bar'));
        self::assertSame(0, $fake->delayedSize('baz'));
        await $db->close();
    }

    public async function testDelayedJobsAreStillPushed(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->later(10, self::JOB, '', 'foo');

        $fake->assertPushedOn('foo', self::JOB);
        await $db->close();
    }

    public async function testCreationTimeOfOldestPendingJob(
    ): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        self::assertNull($fake->creationTimeOfOldestPendingJob('foo'));

        $before = \time();
        await $fake->push(self::JOB, '', 'foo');
        await $fake->push(self::OTHER, '', 'foo');

        $oldest = $fake->creationTimeOfOldestPendingJob('foo');
        self::assertTrue($oldest is int && $oldest >= $before);
        self::assertTrue($oldest is int && $oldest <= \time());
        await $db->close();
    }

    public async function testReservedJobs(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->reserve(self::JOB, 'foo');
        $fake->reserve(self::OTHER, 'bar');

        $reserved = $fake->reservedJobs('foo');

        self::assertSame(1, $reserved->count());
        $first = $reserved->first() as InspectedJob;
        self::assertSame(self::JOB, $first->name);
        self::assertSame('foo', $first->queue);
        self::assertSame(2, $fake->allReservedJobs()->count());
        self::assertSame(2, $fake->totalReservedSize());
        self::assertSame(1, $fake->reservedSize('foo'));
        self::assertSame(0, $fake->reservedSize('baz'));
        await $db->close();
    }

    public async function testReservedJobsAreNotPushed(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->reserve(self::JOB, 'foo');

        $fake->assertNotPushed(self::JOB);
        await $db->close();
    }

    public async function testClearReserved(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->reserve(self::JOB, 'foo');
        $fake->reserve(self::OTHER, 'bar');

        $fake->clearReserved();

        self::assertSame(0, $fake->reservedSize('foo'));
        self::assertSame(0, $fake->reservedSize('bar'));
        await $db->close();
    }

    public async function testGetRawPushes(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->pushRaw('some-payload', null, dict['options' => 'yeah']);
        $fake->pushRaw(
            'some-other-payload',
            'my-queue',
            dict['options' => 'also yeah'],
        );

        self::assertEquals(
            vec[
                shape(
                    'payload' => 'some-payload',
                    'queue' => null,
                    'options' => dict['options' => 'yeah'],
                ),
                shape(
                    'payload' => 'some-other-payload',
                    'queue' => 'my-queue',
                    'options' => dict['options' => 'also yeah'],
                ),
            ],
            $fake->rawPushes(),
        );
        await $db->close();
    }

    public async function testPushedRaw(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->pushRaw('some-payload', null, dict['options' => 'yeah']);
        $fake->pushRaw(
            'some-other-payload',
            'my-queue',
            dict['options' => 'also yeah'],
        );

        self::assertCount(2, $fake->pushedRaw());
        $pushedRaw = $fake->pushedRaw(
            ($payload, $_queue, $_options) ==> $payload === 'some-payload',
        );
        self::assertCount(1, $pushedRaw);
        self::assertSame('some-payload', $pushedRaw[0]['payload']);
        self::assertNull($pushedRaw[0]['queue']);
        self::assertCount(
            1,
            $fake->pushedRaw(
                ($payload, $queue, $options) ==>
                    $payload === 'some-other-payload' &&
                    $queue === 'my-queue' &&
                    ($options['options'] ?? null) === 'also yeah',
            ),
        );
        self::assertCount(
            0,
            $fake->pushedRaw(
                ($_payload, $_queue, $options) ==> C\is_empty($options),
            ),
        );
        await $db->close();
    }

    public async function testInterceptsJobsPushedOntoTheJobQueue(
    ): Awaitable<void> {
        list($fake, $queue, $db) = await $this->fake();
        await $queue->push(self::JOB, 'queued', 0);

        $fake->assertPushed(
            self::JOB,
            ($job, $_queue, $data) ==>
                $job['payload'] === 'queued' && $data === 'queued',
        );
        self::assertSame(0, await $queue->size());
        $fake->stopIntercepting();
        await $db->close();
    }

    private static function job(): QueuedCommand {
        return new QueuedCommand(shape('name' => self::JOB, 'payload' => ''));
    }

    private static function chained(
        vec<QueuedCommand> $chain,
        string $payload = '',
    ): QueuedCommand {
        return (
            new QueuedCommand(
                shape('name' => self::CHAINED, 'payload' => $payload),
            )
        )->chain($chain);
    }

    private static function closure(): string {
        return (new CallQueuedClosure('test', async $_job ==> {}))->jobName();
    }

    public async function testPendingJobsAcceptsUnitEnums(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB, '', 'foo');
        await $fake->push(self::OTHER, '', 'bar');

        $pending = $fake->pendingJobs('foo');

        self::assertSame(1, $pending->count());
        self::assertSame(self::JOB, ($pending->first() as InspectedJob)->name);
        await $db->close();
    }

    public async function testTotalPendingSize(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->push(self::JOB, '', 'foo');
        await $fake->push(self::OTHER, '', 'bar');

        self::assertSame(2, $fake->totalPendingSize());
        await $db->close();
    }

    public async function testAllDelayedJobs(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->later(10, self::JOB, '', 'foo');
        await $fake->later(10, self::OTHER, '', 'bar');

        $delayed = $fake->allDelayedJobs()->all();

        self::assertCount(2, $delayed);
        self::assertCount(
            2,
            \HH\Lib\Keyset\map($delayed, $job ==> (string)$job->uuid),
        );
        self::assertTrue(C\any($delayed, $job ==> $job->name === self::JOB));
        self::assertTrue(C\any($delayed, $job ==> $job->name === self::OTHER));
        await $db->close();
    }

    public async function testTotalDelayedSize(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->later(10, self::JOB, '', 'foo');
        await $fake->later(10, self::OTHER, '', 'bar');

        self::assertSame(2, $fake->totalDelayedSize());
        await $db->close();
    }

    public async function testDelayedSize(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        await $fake->later(10, self::JOB, '', 'foo');
        await $fake->later(10, self::OTHER, '', 'bar');

        self::assertSame(1, $fake->delayedSize('foo'));
        self::assertSame(1, $fake->delayedSize('bar'));
        self::assertSame(0, $fake->delayedSize('baz'));
        await $db->close();
    }

    public async function testAllReservedJobs(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->reserve(self::JOB, 'foo');
        $fake->reserve(self::OTHER, 'bar');

        $reserved = $fake->allReservedJobs()->all();

        self::assertCount(2, $reserved);
        self::assertTrue(C\any($reserved, $job ==> $job->name === self::JOB));
        self::assertTrue(C\any($reserved, $job ==> $job->name === self::OTHER));
        await $db->close();
    }

    public async function testTotalReservedSize(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->reserve(self::JOB, 'foo');
        $fake->reserve(self::OTHER, 'bar');

        self::assertSame(2, $fake->totalReservedSize());
        await $db->close();
    }

    public async function testReservedSize(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->reserve(self::JOB, 'foo');
        $fake->reserve(self::OTHER, 'bar');

        self::assertSame(1, $fake->reservedSize('foo'));
        self::assertSame(1, $fake->reservedSize('bar'));
        self::assertSame(0, $fake->reservedSize('baz'));
        await $db->close();
    }

    public async function testRawPushesAcceptUnitEnums(): Awaitable<void> {
        list($fake, $_queue, $db) = await $this->fake();
        $fake->pushRaw('some-payload', 'foo', dict['options' => 'yeah']);

        self::assertEquals(
            vec[shape(
                'payload' => 'some-payload',
                'queue' => 'foo',
                'options' => dict['options' => 'yeah'],
            )],
            $fake->rawPushes(),
        );
        self::assertCount(
            1,
            $fake->pushedRaw(
                ($payload, $queue, $options) ==> $payload === 'some-payload' &&
                    $queue === 'foo' &&
                    ($options['options'] ?? null) === 'yeah',
            ),
        );
        await $db->close();
    }
}

<<__EntryPoint>>
async function laravel_support_testing_queue_fake_test(): Awaitable<void> {
    await (new SupportTestingQueueFakeTest())->run();
}
