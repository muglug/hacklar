namespace Hacklar\Test\Laravel\Integration\Queue;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{Queue, RedisQueue, WorkerEvent};
use type Illuminate\Queue\Events\{JobQueued, JobQueueing};
use type Illuminate\Queue\Jobs\{InspectedJob, RedisJob};
use type Illuminate\Redis\Connections\Connection;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Integration/Queue/RedisQueueTest.php
 * and the queue-name cases of tests/Queue/QueueRedisQueueTest.php.
 *
 * The cases run against the configured server when TEST_LARAVEL_REDIS=1
 * (make test-redis sets it). Each case opens the queue on a connection
 * with its own random key prefix, so listing the connection's queues sees
 * only that case's. Hack-forced differences:
 *  - A job is a registered job name and its payload string, not a
 *    serialized object; pushRaw unwraps Laravel's payload JSON, so a popped
 *    job's raw body is the pushed data and its name is the job name.
 *  - Each queue keeps its jobs in one hash with one sorted set scored by
 *    when each job is due (see LuaScripts), so the cases count jobs with
 *    size(), pendingSize() and delayedSize() instead of reading the
 *    queues:name list and its :delayed and :reserved sets.
 *  - A popped job only marks delete() and release(), as every Hack job
 *    does; the queue's deleteReserved and deleteAndRelease settle it.
 *  - JobQueueing and JobQueued go to the dispatcher setEventDispatcher()
 *    gives and carry the job name.
 *  - InspectedJob::$createdAt is a Unix timestamp, not a Carbon instance.
 *  - getQueue() names the queue's hash slot ({jobs} or {jobs:name}) and
 *    getQueueRedisKey() its job hash, with the connection prefix.
 *
 * Left out: testBlockingPop and testBlockingPopProperly* (no block_for:
 * the worker polls), the expire/retry_after cases (reservations last 60
 * seconds and pop reserves expired ones again), the migrate cases and
 * testBulkPushScriptCreatesOneNotificationPerJob (no notify list),
 * testDelayedJobsWorkWithPhpRedisSerializationEnabled (no phpredis
 * serializer), testBulkPushesDelayedJobsOntoDelayedQueue (Hack jobs have
 * no Delay attribute object), testQueueNamesCanBeEnums (queue names are
 * strings), and QueueRedisQueueTest's phpredis and Predis cluster doubles.
 *
 * Left out by name:
 * - Blocking pops (no block_for: the worker polls):
 *   testBlockingPopProperlyPopsJobOffOfRedis,
 *   testBlockingPopProperlyPopsExpiredJobs.
 * - Expire/retry_after cases (reservations last 60 seconds and pop reserves
 *   expired ones again): testPopPopsDelayedJobOffOfRedisWhenExpireNull,
 *   testNotExpireJobsWhenExpireNull, testExpireJobsWhenExpireSet.
 * - Migrate cases (no separate delayed-queue migration script):
 *   testMigrateMoreThan100Jobs.
 */
// Exposes RedisQueue's protected key and queue-name helpers.
final class RedisQueueTestQueue extends RedisQueue {
    public function allQueueNamesPublic(): Awaitable<vec<string>> {
        return $this->allQueueNames();
    }

    public function getQueueRedisKeyPublic(?string $queue = null): string {
        return $this->getQueueRedisKey($queue);
    }

    public function isClusterConnectionPublic(): bool {
        return $this->isClusterConnection();
    }
}

final class RedisQueueTest extends TestCase {
    private ?Connection $connection = null;

    private function setQueue(): ?RedisQueueTestQueue {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return null;
        $this->connection =
            \App\redis('laravel-queue-test:'.\bin2hex(\random_bytes(8)).':');
        return new RedisQueueTestQueue($this->connection);
    }

    public async function testExpiredJobsArePopped(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->later(1000, 'job', '0');
        await $queue->later(-200, 'job', '1');
        await $queue->later(-300, 'job', '2');
        await $queue->later(-100, 'job', '3');

        self::assertSame('2', (await $queue->pop() as nonnull)->getRawBody());
        self::assertSame('1', (await $queue->pop() as nonnull)->getRawBody());
        self::assertSame('3', (await $queue->pop() as nonnull)->getRawBody());
        self::assertNull(await $queue->pop());
        self::assertSame(1, await $queue->delayedSize());
        self::assertSame(3, await $queue->reservedSize());
    }

    public async function testPopProperlyPopsJobOffOfRedis(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', 'payload');

        $job = await $queue->pop();
        self::assertTrue($job is RedisJob);
        $job as nonnull;
        self::assertSame('job', $job->getName());
        self::assertSame('payload', $job->getRawBody());
        self::assertSame(1, $job->attempts());
        self::assertSame('default', $job->getQueue());
        self::assertSame(1, await $queue->reservedSize());
        self::assertNull(await $queue->pop());
    }

    public async function testPopProperlyPopsDelayedJobOffOfRedis(
    ): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->later(-10, 'job', 'payload');

        $job = await $queue->pop();
        self::assertSame('payload', $job?->getRawBody());
        self::assertSame(0, await $queue->delayedSize());
        self::assertSame(1, await $queue->reservedSize());
    }

    public async function testRelease(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '30');

        $job = await $queue->pop() as RedisJob;
        await $queue->deleteAndRelease('default', $job, 1000);

        self::assertSame(1, await $queue->delayedSize());
        $delayed = await $queue->delayedJobs();
        self::assertCount(1, $delayed);
        self::assertSame(1, ($delayed->first() as nonnull)->attempts);
        self::assertNull(await $queue->pop());
    }

    public async function testReleaseInThePast(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '30');

        $job = await $queue->pop() as RedisJob;
        await $queue->deleteAndRelease('default', $job, -3);

        self::assertTrue(await $queue->pop() is RedisJob);
    }

    public async function testDelete(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '30');

        $job = await $queue->pop() as RedisJob;
        await $queue->deleteReserved('default', $job);

        self::assertSame(0, await $queue->size());
        self::assertNull(await $queue->pop());
    }

    public async function testClear(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '30');
        await $queue->push('job', '40');

        self::assertSame(2, await $queue->clear());
        self::assertSame(0, await $queue->size());
    }

    public async function testSize(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        self::assertSame(0, await $queue->size());
        await $queue->push('job', '1');
        self::assertSame(1, await $queue->size());
        await $queue->later(60, 'job', '2');
        self::assertSame(2, await $queue->size());
        await $queue->push('job', '3');
        self::assertSame(3, await $queue->size());
        $job = await $queue->pop() as RedisJob;
        self::assertSame(3, await $queue->size());
        await $queue->deleteReserved('default', $job);
        self::assertSame(2, await $queue->size());
    }

    public async function testPushJobQueueingAndJobQueuedEvents(
    ): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        $events = new Dispatcher<WorkerEvent>();
        $dispatched = new Ref<vec<WorkerEvent>>(vec[]);
        $events->listen(async $event ==> {
            $dispatched->value[] = $event;
        });
        $queue->setEventDispatcher($events);

        $id = await $queue->push('job', '5');

        self::assertCount(2, $dispatched->value);
        $queueing = $dispatched->value[0];
        $queued = $dispatched->value[1];
        self::assertTrue($queueing is JobQueueing);
        self::assertTrue($queued is JobQueued);
        $queueing as JobQueueing;
        $queued as JobQueued;
        self::assertSame('job', $queueing->job);
        self::assertSame('job', $queued->job);
        self::assertSame($id, $queued->id);
    }

    public async function testBulkJobQueuedEvent(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        $events = new Dispatcher<WorkerEvent>();
        $dispatched = new Ref<vec<WorkerEvent>>(vec[]);
        $events->listen(async $event ==> {
            $dispatched->value[] = $event;
        });
        $queue->setEventDispatcher($events);

        await $queue->bulk(vec['job', 'job', 'job'], '5');

        self::assertCount(
            3,
            Vec\filter($dispatched->value, $event ==> $event is JobQueueing),
        );
        self::assertCount(
            3,
            Vec\filter($dispatched->value, $event ==> $event is JobQueued),
        );
    }

    public async function testPendingJobs(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        $id = await $queue->push('job', '99');

        $pending = await $queue->pendingJobs();

        self::assertCount(1, $pending);
        $job = $pending->first() as InspectedJob;
        self::assertSame('job', $job->name);
        self::assertSame(0, $job->attempts);
        self::assertSame($id, $job->uuid);
        self::assertNotNull($job->createdAt);
        self::assertSame('default', $job->queue);
    }

    public async function testDelayedJobs(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->later(60, 'job', '99');

        $delayed = await $queue->delayedJobs();

        self::assertCount(1, $delayed);
        $job = $delayed->first() as InspectedJob;
        self::assertSame('job', $job->name);
        self::assertSame(0, $job->attempts);
        self::assertNotNull($job->uuid);
        self::assertNotNull($job->createdAt);
        self::assertSame('default', $job->queue);
        self::assertCount(0, await $queue->pendingJobs());
    }

    public async function testReservedJobs(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '99');
        await $queue->pop();

        $reserved = await $queue->reservedJobs();

        self::assertCount(1, $reserved);
        $job = $reserved->first() as InspectedJob;
        self::assertSame('job', $job->name);
        self::assertSame(1, $job->attempts);
        self::assertNotNull($job->uuid);
        self::assertSame('default', $job->queue);
    }

    public async function testAllPendingJobs(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '1');
        await $queue->pushOn('emails', 'job', '2');

        $pending = await $queue->allPendingJobs();

        self::assertCount(2, $pending);
        self::assertSame(
            vec['default', 'emails'],
            self::queues($pending->all()),
        );
    }

    public async function testAllDelayedJobs(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->later(60, 'job', '1');
        await $queue->laterOn('emails', 60, 'job', '2');

        $delayed = await $queue->allDelayedJobs();

        self::assertCount(2, $delayed);
        self::assertSame(
            vec['default', 'emails'],
            self::queues($delayed->all()),
        );
    }

    public async function testAllReservedJobs(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '1');
        await $queue->pushOn('emails', 'job', '2');
        await $queue->pop();
        await $queue->pop('emails');

        $reserved = await $queue->allReservedJobs();

        self::assertCount(2, $reserved);
        self::assertSame(
            vec['default', 'emails'],
            self::queues($reserved->all()),
        );
        self::assertSame(1, ($reserved->first() as nonnull)->attempts);
    }

    public async function testTotalSize(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '1');
        await $queue->pushOn('emails', 'job', '2');
        await $queue->later(60, 'job', '3');

        self::assertSame(3, await $queue->totalSize());
    }

    public async function testTotalPendingSize(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '1');
        await $queue->pushOn('emails', 'job', '2');

        self::assertSame(2, await $queue->totalPendingSize());
    }

    public async function testTotalDelayedSize(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->later(60, 'job', '1');
        await $queue->laterOn('emails', 60, 'job', '2');

        self::assertSame(2, await $queue->totalDelayedSize());
    }

    public async function testTotalReservedSize(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '1');
        await $queue->pushOn('emails', 'job', '2');
        await $queue->pop();
        await $queue->pop('emails');

        self::assertSame(2, await $queue->totalReservedSize());
    }

    public async function testBulkPushesAllJobsOntoQueue(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->bulk(vec['job.1', 'job.2', 'job.3'], '', 'bulk-test');

        self::assertSame(3, await $queue->size('bulk-test'));
        $seen = vec[];
        for ($i = 0; $i < 3; $i++)
            $seen[] = (await $queue->pop('bulk-test') as nonnull)->getName();
        self::assertSame(vec['job.1', 'job.2', 'job.3'], Vec\sort($seen));
        self::assertNull(await $queue->pop('bulk-test'));
    }

    public async function testPayloadHooksAreAppliedToTheQueuedPayload(
    ): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        $events = new Dispatcher<WorkerEvent>();
        $payloads = new Ref<vec<string>>(vec[]);
        $events->listen(async $event ==> {
            if ($event is JobQueued) $payloads->value[] = $event->payload;
        });
        $queue->setEventDispatcher($events);
        $receivedQueue = new Ref<?string>(null);
        Queue::createPayloadUsing(($_connection, $queue, $_payload) ==> {
            $receivedQueue->value = $queue;
            return dict['custom' => 'taylor'];
        });
        Queue::createPayloadUsing(
            ($_connection, $_queue, $_payload) ==> dict['bar' => 'foo'],
        );

        try {
            await $queue->push('foo', 'data');
        } finally {
            Queue::createPayloadUsing(null);
        }

        $decoded =
            \json_decode($payloads->value[0], true, 512, \JSON_FB_HACK_ARRAYS);
        $payload = $decoded is dict<_, _> ? dict($decoded) : dict[];
        self::assertSame('foo', $payload['job'] ?? null);
        self::assertSame('data', $payload['data'] ?? null);
        self::assertSame('taylor', $payload['custom'] ?? null);
        self::assertSame('foo', $payload['bar'] ?? null);
        self::assertSame('default', $receivedQueue->value);
        self::assertSame(
            'data',
            (await $queue->pop() as nonnull)->getRawBody(),
        );
    }

    public async function testLaterAcceptsADateTimeDelay(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->later(
            (new \DateTimeImmutable())->setTimestamp(\time() - 100),
            'job',
            'due',
        );
        await $queue->later(
            (new \DateTimeImmutable())->setTimestamp(\time() + 1000),
            'job',
            'not-due',
        );

        self::assertSame('due', (await $queue->pop() as nonnull)->getRawBody());
        self::assertNull(await $queue->pop());
        self::assertSame(1, await $queue->delayedSize());
    }

    public async function testBulkPushesManyJobsOntoQueue(): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        $jobs = vec[];
        for ($i = 0; $i < 1050; $i++)
            $jobs[] = 'job.'.$i;

        await $queue->bulk($jobs, '', 'bulk-many');

        self::assertSame(1050, await $queue->size('bulk-many'));
    }

    public async function testAllQueueNamesReturnsQueuesAcrossMultipleQueues(
    ): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        await $queue->push('job', '1');
        await $queue->pushOn('emails', 'job', '2');
        await $queue->pushOn('notifications', 'job', '3');

        self::assertSame(
            vec['default', 'emails', 'notifications'],
            Vec\sort(await $queue->allQueueNamesPublic()),
        );
    }

    public function testGetQueueNamesTheHashSlot(): void {
        $queue = $this->setQueue();
        if ($queue is null) return;
        self::assertSame('{jobs}', $queue->getQueue(null));
        self::assertSame('{jobs:emails}', $queue->getQueue('emails'));
        self::assertSame(
            ($this->connection as nonnull)->key('{jobs:emails}', 'data'),
            $queue->getQueueRedisKeyPublic('emails'),
        );
        self::assertSame(
            $this->connection?->isCluster(),
            $queue->isClusterConnectionPublic(),
        );
        self::assertSame($this->connection, $queue->getRedis());
        self::assertSame($this->connection, $queue->getConnection());
    }

    public async function testCreationTimeOfOldestPendingJob(
    ): Awaitable<void> {
        $queue = $this->setQueue();
        if ($queue is null) return;
        self::assertNull(await $queue->creationTimeOfOldestPendingJob());
        $before = \time();
        await $queue->push('job', '1');
        await $queue->later(60, 'job', '2');

        $oldest = await $queue->creationTimeOfOldestPendingJob();
        self::assertNotNull($oldest);
        self::assertGreaterThanOrEqual($before, $oldest as nonnull);
    }

    private static function queues(dict<int, InspectedJob> $jobs): vec<string> {
        return Vec\sort(Vec\map($jobs, $job ==> $job->queue ?? ''));
    }
}

<<__EntryPoint>>
async function laravel_integration_redis_queue_test(): Awaitable<void> {
    await (new RedisQueueTest())->run();
}
