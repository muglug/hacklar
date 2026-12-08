namespace Hacklar\Test\Laravel\Queue;

use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{FailoverQueue, NullQueue, Queue};
use type Illuminate\Queue\Events\QueueFailedOver;
use type Illuminate\Queue\Jobs\Job;
use type Hacklar\Test\Laravel\TestCase;

/**
 * Port of laravel/framework tests/Queue/FailoverQueueTest.php.
 *
 * The failover queue holds its driver queues, which the FailoverConnector
 * resolves through the queue manager, instead of asking a mocked manager
 * for each connection; the doubles are a recording driver queue that
 * fails or accepts each push. QueueFailedOver goes to a typed dispatcher.
 * Pushes are the driver's publish of a delivery ID, job name, payload and
 * due time.
 *
 * Laravel's push, pushRaw, later and bulk fail over the same way, and pop
 * and the size and inspection methods read the first connection.
 *
 * Left out: test_bulk_respects_job_delays, since Hack jobs are pushed by
 * name with their delay; the Delay attribute is read when the job is
 * pushed (Attributes\ReadsQueueAttributes::queueAttributeDelay) rather
 * than by the failover queue's bulk().
 */
final class FailoverQueueTest extends TestCase {
    public async function test_push_fails_over_on_exception(): Awaitable<void> {
        $events = new Dispatcher<QueueFailedOver>();
        $failedOver = new Ref<vec<QueueFailedOver>>(vec[]);
        $events->listen(async $event ==> {
            $failedOver->value[] = $event;
        });
        $redis = new FailoverTestQueue(true);
        $sync = new FailoverTestQueue(false);
        $failover = new FailoverQueue(
            vec[tuple('redis', $redis), tuple('sync', $sync)],
            $events,
        );

        await $failover->publish('id', 'some-job', '', \time());

        self::assertSame(vec[], $redis->pushed);
        self::assertSame(vec['some-job'], $sync->pushed);
        self::assertCount(1, $failedOver->value);
        self::assertSame('redis', $failedOver->value[0]->connectionName);
        self::assertSame('some-job', $failedOver->value[0]->command);
        self::assertSame(
            'error',
            $failedOver->value[0]->exception->getMessage(),
        );
    }

    public async function test_push_throws_when_every_connection_fails(
    ): Awaitable<void> {
        $failover = new FailoverQueue(vec[
            tuple('redis', new FailoverTestQueue(true)),
            tuple('sqs', new FailoverTestQueue(true)),
        ]);

        await self::assertThrowsAsync(
            \Exception::class,
            () ==> $failover->publish('id', 'some-job', '', \time()),
            'error',
        );
    }

    public async function test_laravel_pushes_fail_over(): Awaitable<void> {
        $events = new Dispatcher<QueueFailedOver>();
        $failedOver = new Ref<vec<QueueFailedOver>>(vec[]);
        $events->listen(async $event ==> {
            $failedOver->value[] = $event;
        });
        $redis = new FailoverTestQueue(true);
        $sync = new FailoverTestQueue(false);
        $failover = new FailoverQueue(
            vec[tuple('redis', $redis), tuple('sync', $sync)],
            $events,
        );

        $id = await $failover->push('pushed', 'data');
        await $failover->later(10, 'later', 'data');
        await $failover->bulk(vec['bulk.1', 'bulk.2']);
        await $failover->pushRaw(
            \json_encode(dict['job' => 'raw', 'data' => '']) as string,
        );

        self::assertNotSame('', $id);
        self::assertSame(
            vec['pushed', 'later', 'bulk.1', 'bulk.2', 'raw'],
            $sync->pushed,
        );
        // The redis connection stays failing, so only its first failure
        // raises QueueFailedOver.
        self::assertCount(1, $failedOver->value);
        self::assertSame('pushed', $failedOver->value[0]->command);
    }

    public async function test_pop_and_sizes_use_the_first_connection(
    ): Awaitable<void> {
        $failover = new FailoverQueue(vec[
            tuple('null', new NullQueue()),
            tuple('sync', new FailoverTestQueue(false)),
        ]);

        self::assertNull(await $failover->pop());
        self::assertSame(0, await $failover->pendingSize());
        self::assertSame(0, await $failover->delayedSize());
        self::assertSame(0, await $failover->reservedSize());
        self::assertSame(0, await $failover->totalSize());
        self::assertCount(0, await $failover->pendingJobs());
        self::assertCount(0, await $failover->allReservedJobs());
        self::assertNull(await $failover->creationTimeOfOldestPendingJob());
    }

    public async function test_null_queue_discards_pushes(): Awaitable<void> {
        $queue = new NullQueue();

        self::assertSame('', await $queue->push('job', 'data'));
        self::assertSame('', await $queue->later(10, 'job', 'data'));
        self::assertSame('', await $queue->pushRaw('{}'));
        await $queue->bulk(vec['job']);
        self::assertNull(await $queue->pop());
        self::assertSame(0, await $queue->size());
        self::assertSame(0, await $queue->totalSize());
        self::assertSame($queue, $queue->forQueue('default'));
        self::assertNotSame($queue, $queue->forQueue('emails'));
    }

    public async function test_other_operations_use_the_first_connection(
    ): Awaitable<void> {
        $failover = new FailoverQueue(vec[
            tuple('null', new NullQueue()),
            tuple('sync', new FailoverTestQueue(false)),
        ]);

        self::assertNull(await $failover->claim());
        self::assertSame(0, await $failover->size());
        self::assertSame(0, await $failover->clear());
    }
}

// A driver queue that records the job names it accepts, or fails each
// push with "error".
final class FailoverTestQueue extends Queue {
    public vec<string> $pushed = vec[];

    public function __construct(private bool $fails) {}

    public function outbox(): \Hacklar\QueueOutbox {
        return (new NullQueue())->outbox();
    }

    <<__Override>>
    public function newJob(
        \Hacklar\QueueJob $_reserved,
        string $_name,
        string $_queue,
        string $_connection,
        ?\Hacklar\QueuedCommand $_command,
        ?\Hacklar\JobPolicy $_policy,
    ): Job {
        throw new \LogicException('The test queue holds no jobs');
    }

    public async function publish(
        string $_id,
        string $name,
        string $_payload,
        int $_at,
    ): Awaitable<void> {
        if ($this->fails) throw new \Exception('error');
        $this->pushed[] = $name;
    }

    public async function claim(): Awaitable<?\Hacklar\QueueJob> {
        return null;
    }

    public async function finish(
        \Hacklar\QueueJob $_job,
        ?int $_resumeAt,
    ): Awaitable<void> {}

    public async function status(): Awaitable<\Hacklar\QueueStatus> {
        return
            shape('ready' => 0, 'delayed' => 0, 'reserved' => 0, 'failed' => 0);
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        return vec[];
    }

    public async function retry(string $_id): Awaitable<bool> {
        return false;
    }
}

<<__EntryPoint>>
async function laravel_queue_failover_queue_test(): Awaitable<void> {
    await (new FailoverQueueTest())->run();
}
