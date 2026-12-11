namespace Hacklar\Test;

use namespace HH\Lib\{SecureRandom, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\{RedisQueue, Worker, WorkerEvent, WorkerOptions};
use type Illuminate\Queue\Events\{
    JobAttempted,
    JobExceptionOccurred,
    JobFailed,
    JobPopped,
    JobPopping,
    JobProcessed,
    JobProcessing,
    JobReleased,
    JobReleasedAfterException,
};
use type Hacklar\{JobQueue, ReleaseJob, WorkerEvents};

<<__EntryPoint>>
async function test_queue_delivery_events(): Awaitable<void> {
    $lane = 'delivery-events-'.SecureRandom\string(12, 'abcdef0123456789');
    $redis = \App\setting('TEST_QUEUE_DELIVERY_REDIS', '') === '1';
    $db = await \App\connect(null, ':memory:');
    $transport = $redis
        ? new RedisQueue(\App\redis('hacklar:test:'.$lane.':'), $lane)
        : null;
    try {
        await Migrator::run($db, \App\migrations($db->dialect()));
        $queue = new JobQueue($db, $transport, null, null, $lane);
        try {
            await queue_delivery_event_contract(
                $queue,
                $redis ? 'redis' : 'database',
                $lane,
            );
        } finally {
            await $queue->clear();
            await $queue->forgetFailed(null, \time());
        }
    } finally {
        await $db->close();
    }
    echo "Queue delivery lifecycle events OK\n";
}

async function queue_delivery_event_contract(
    JobQueue $queue,
    string $connection,
    string $lane,
): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $observed = new Ref<vec<WorkerEvent>>(vec[]);
    $failedCount = new Ref<?int>(null);
    $queue->manage(
        'delivery.event',
        async ($attempt, $payload) ==> {
            if ($payload === 'release' && $attempt->number === 1)
                throw new ReleaseJob(0);
            if ($payload === 'retry' || $payload === 'fail')
                throw new \RuntimeException($payload);
        },
        $payload ==> shape(
            'tries' => $payload === 'fail' ? 1 : 2,
            'backoff' => vec[600],
        ),
    );
    $events->listen(async $event ==> {
        if ($event is JobProcessing)
            throw new \RuntimeException('isolated queue event listener');
    });
    $events->listen(async $event ==> {
        $observed->value[] = $event;
        if ($event is JobFailed)
            $failedCount->value = (await $queue->status())['failed'];
    });

    $worker = new Worker(
        () ==> false,
        async ($_connection, $_lane) ==> false,
        async ($_connection, $_lane) ==> null,
        $events,
    );
    $run = () ==> $worker->runNextJob(
        $connection,
        dict[$lane => () ==> $queue->workOne($events)],
        new WorkerOptions('default', vec[], 128, null, 0, null),
    );
    await $run();
    $idle = assert_delivery_event_types($observed, vec['JobPopping'])[0]
        as JobPopping;
    invariant(
        $idle->connectionName === $connection && $idle->queue === $lane,
        'Idle polls still identify the queue being checked',
    );

    $id = await $queue->push('delivery.event', 'success');
    await $run();
    list($_pop, $popped, $processing, $processed, $attempted) =
        assert_delivery_event_types($observed, vec[
            'JobPopping',
            'JobPopped',
            'JobProcessing',
            'JobProcessed',
            'JobAttempted',
        ]);
    $job = shape(
        'id' => $id,
        'name' => 'delivery.event',
        'queue' => $lane,
        'attempts' => 1,
    );
    $processed = $processed as JobProcessed;
    $attempted = $attempted as JobAttempted;
    $popped = $popped as JobPopped;
    $processing = $processing as JobProcessing;
    invariant(
        $popped->connectionName === $connection &&
            $popped->job === $job &&
            $processing->connectionName === $connection &&
            $processing->job === $job &&
            $processed->connectionName === $connection &&
            $processed->job === $job &&
            $processed->duration is nonnull &&
            $processed->duration >= 0.0 &&
            $attempted->duration === $processed->duration &&
            $attempted->connectionName === $connection &&
            $attempted->memoryUsage is nonnull &&
            $attempted->memoryUsage >= 0.0 &&
            $attempted->successful(),
        'Delivery events share the claimed job identity and include attempt metrics',
    );

    $released = await $queue->push('delivery.event', 'release');
    await $run();
    $releaseEvent = assert_delivery_event_types($observed, vec[
        'JobPopping',
        'JobPopped',
        'JobProcessing',
        'JobProcessed',
        'JobReleased',
        'JobAttempted',
    ])[4] as JobReleased;
    invariant(
        $releaseEvent->connectionName === $connection &&
            $releaseEvent->job['id'] === $released,
        'Explicit release identifies the settled delivery',
    );
    await $run();
    $second = assert_delivery_event_types($observed, vec[
        'JobPopping',
        'JobPopped',
        'JobProcessing',
        'JobProcessed',
        'JobAttempted',
    ])[4] as JobAttempted;
    invariant(
        $second->job['id'] === $released && $second->job['attempts'] === 2,
        'Explicit release preserves the id and increments the next attempt',
    );

    $delayed = await $queue->push('delivery.event', 'retry');
    $retry = await observe_delivery_failure($queue, $events, 'retry');
    $retryEvents = assert_delivery_event_types($observed, vec[
        'JobPopping',
        'JobPopped',
        'JobProcessing',
        'JobExceptionOccurred',
        'JobReleasedAfterException',
        'JobAttempted',
    ]);
    $afterException = $retryEvents[4] as JobReleasedAfterException;
    $retryAttempt = $retryEvents[5] as JobAttempted;
    $raised = $retryEvents[3] as JobExceptionOccurred;
    invariant(
        $raised->exception === $retry &&
            $raised->connectionName === $connection &&
            $raised->job['id'] === $delayed &&
            $afterException->backoff === 600 &&
            $afterException->exception === $retry &&
            $afterException->connectionName === $connection &&
            $afterException->job === $raised->job &&
            $retryAttempt->exception === $retry &&
            !$retryAttempt->successful(),
        'Exception retry events carry the actual error and effective backoff',
    );

    $failedId = await $queue->push('delivery.event', 'fail');
    $failure = await observe_delivery_failure($queue, $events, 'fail');
    $failedEvents = assert_delivery_event_types($observed, vec[
        'JobPopping',
        'JobPopped',
        'JobProcessing',
        'JobFailed',
        'JobExceptionOccurred',
        'JobAttempted',
    ]);
    $terminal = $failedEvents[3] as JobFailed;
    invariant(
        $terminal->exception === $failure &&
            $terminal->connectionName === $connection &&
            $terminal->job['id'] === $failedId &&
            $failedCount->value === 1,
        'A terminal failure emits after persistence and does not schedule another attempt',
    );
}

function assert_delivery_event_types(
    Ref<vec<WorkerEvent>> $observed,
    vec<string> $expected,
): vec<WorkerEvent> {
    $actual = $observed->value;
    $observed->value = vec[];
    $names = Vec\map(
        $actual,
        $event ==>
            Str\strip_prefix(\get_class($event), 'Illuminate\\Queue\\Events\\'),
    );
    invariant(
        $names === $expected,
        'Unexpected sequence: %s',
        Str\join($names, ', '),
    );
    return $actual;
}

async function observe_delivery_failure(
    JobQueue $queue,
    Dispatcher<WorkerEvent> $events,
    string $message,
): Awaitable<\RuntimeException> {
    try {
        await $queue->workOne($events);
    } catch (\RuntimeException $failure) {
        invariant(
            $failure->getMessage() === $message,
            'Expected the original job failure',
        );
        return $failure;
    }
    invariant_violation('Expected a queue delivery to throw');
}
