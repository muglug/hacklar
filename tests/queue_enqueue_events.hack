namespace Hacklar\Test;

use namespace HH\Lib\{C, SecureRandom, Vec};
use type HH\Lib\Ref;
use type Illuminate\Bus\Dispatcher;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Queue\{RedisQueue, SqsQueue};
use type Illuminate\Queue\Events\{JobQueued, JobQueueing};
use type Illuminate\Support\Testing\Fakes\QueueFake;
use type Hacklar\Testing\FakeHttpClient;
use type Hacklar\{
    JobQueue,
    JobEnqueueEvents,
    QueueBatchFailure,
    QueueConnections,
    QueuedCommand,
    WorkerEvents,
};

case type EnqueueEvent = JobQueueing | JobQueued;

<<__EntryPoint>>
async function enqueue_event_tests(): Awaitable<void> {
    $lane = 'enqueue-'.SecureRandom\string(12, 'abcdef0123456789');
    $redis = \App\setting('TEST_QUEUE_ENQUEUE_REDIS', '') === '1';
    $db = await \App\connect(null, ':memory:');
    try {
        await Migrator::run($db, \App\migrations($db->dialect()));
        $transport = $redis
            ? new RedisQueue(\App\redis('hacklar:test:'.$lane.':'), $lane)
            : null;
        $queue = new JobQueue($db, $transport, null, null, $lane);
        try {
            await durable_enqueue_events(
                $db,
                $queue,
                $redis ? 'redis' : 'database',
                $lane,
            );
        } finally {
            await $queue->clear();
        }
        await partial_sqs_enqueue_events($db);
        if (!$redis) await application_bus_enqueue_events($db);
    } finally {
        await $db->close();
    }
    echo "Durable queue enqueue events OK\n";
}

async function durable_enqueue_events(
    Connection $db,
    JobQueue $queue,
    string $connection,
    string $lane,
): Awaitable<void> {
    $dispatcher = (new WorkerEvents())->dispatcher;
    $queue->withDeliveryEvents($dispatcher);
    $queue->register('enqueue.live', async $_ ==> {});
    $queue->register('enqueue.capture', async $_ ==> {});
    $trace = new Ref<vec<EnqueueEvent>>(vec[]);
    $delayed = new Ref<vec<int>>(vec[]);
    $dispatcher->listen(async $event ==> {
        if ($event is JobQueueing || $event is JobQueued) {
            $trace->value[] = $event;
            $delayed->value[] = (await $queue->status())['delayed'];
        }
    });

    $bytes = '{"test":27}';
    $id = await $queue->push('enqueue.live', $bytes, 600);
    $before = $trace->value[0] as JobQueueing;
    $after = $trace->value[1] as JobQueued;
    invariant(
        $delayed->value === vec[0, 1] &&
            $before->connectionName === $connection &&
            $before->queue === $lane &&
            $before->job === 'enqueue.live' &&
            $before->payload === $bytes &&
            $before->delay === 600 &&
            $before->payload() === dict['test' => 27] &&
            $after->connectionName === $connection &&
            $after->queue === $lane &&
            $after->id === $id &&
            $after->job === $before->job &&
            $after->payload === $before->payload &&
            $after->delay === $before->delay &&
            $after->payload() === $before->payload(),
        'Dispatch events surround the actual enqueue and identify its accepted delivery',
    );
    await $queue->clear();

    $trace->value = vec[];
    $afterCommit = await $db->transaction(async $tx ==> {
        try {
            await $tx->savepoint(async $inner ==> {
                await $queue->enqueue($inner, 'enqueue.live', 'discarded', 0);
                throw new \DomainException('rollback');
            });
        } catch (\DomainException $_) {
        }
        $staged = await $tx->savepoint(
            $inner ==>
                $queue->enqueue($inner, 'enqueue.live', "\x00committed", 0),
        );
        invariant(
            C\count($trace->value) === 2 &&
                !C\any($trace->value, $event ==> $event is JobQueued),
            'Saving within nested transactions reports attempts without claiming acceptance',
        );
        return $staged;
    });
    $committed = $trace->value[2] as JobQueued;
    invariant(
        $committed->id === $afterCommit &&
            $committed->payload() === "\x00committed" &&
            !isset($trace->value[3]),
        'Only committed jobs emit an acceptance event and opaque payloads remain intact',
    );
    $trace->value = vec[];
    $worked = await $queue->workOne();
    invariant(
        $worked && $trace->value === vec[],
        'The worker consumes the job, and a broker relay does not repeat enqueue events',
    );

    $fake = new QueueFake($queue, keyset['enqueue.capture']);
    $batch = await $queue->pushMany(vec[
        shape('name' => 'enqueue.live', 'payload' => 'one'),
        shape('name' => 'enqueue.capture', 'payload' => 'fake'),
        shape('name' => 'enqueue.live', 'payload' => 'two'),
    ]);
    $fake->assertPushed('enqueue.capture');
    invariant(
        ($trace->value[0] as JobQueueing)->payload === 'one' &&
            ($trace->value[1] as JobQueueing)->payload === 'two' &&
            ($trace->value[2] as JobQueued)->id === $batch[0] &&
            ($trace->value[3] as JobQueued)->id === $batch[2] &&
            !isset($trace->value[4]),
        'Bulk queueing preserves live entry order and excludes faked deliveries',
    );
}

async function partial_sqs_enqueue_events(Connection $db): Awaitable<void> {
    $http = new FakeHttpClient($request ==> {
        $body = JobEnqueueEvents::decodePayload($request['body'] as string)
            as dict<_, _>;
        $entries = ($body['Entries'] ?? null) as vec<_>;
        $first = $entries[0] as dict<_, _>;
        $last = $entries[1] as dict<_, _>;
        return shape(
            'status' => 200,
            'body' => \json_encode(dict[
                'Successful' =>
                    vec[dict['Id' => ($first['Id'] ?? null) as string]],
                'Failed' => vec[dict[
                    'Id' => ($last['Id'] ?? null) as string,
                    'Code' => 'Rejected',
                ]],
            ]) as string,
        );
    });
    $transport = new SqsQueue(
        $db,
        $http,
        'https://sqs.example',
        'https://sqs.example/delivery',
        60,
        'default',
        null,
    );
    $events = (new WorkerEvents())->dispatcher;
    $queue = (new JobQueue($db, $transport))->withDeliveryEvents($events);
    $queue->register('enqueue.sqs', async $_ ==> {});
    $trace = new Ref<vec<EnqueueEvent>>(vec[]);
    $events->listen(async $event ==> {
        if ($event is JobQueueing || $event is JobQueued)
            $trace->value[] = $event;
    });
    try {
        await $queue->pushMany(vec[
            shape('name' => 'enqueue.sqs', 'payload' => 'accepted'),
            shape('name' => 'enqueue.sqs', 'payload' => 'rejected'),
        ]);
        invariant_violation('The rejected entry must still fail the batch');
    } catch (QueueBatchFailure $partial) {
        $confirmed = $trace->value[2] as JobQueued;
        invariant(
            $trace->value[0] is JobQueueing &&
                $trace->value[1] is JobQueueing &&
                $partial->accepted === vec[$confirmed->id] &&
                $confirmed->payload === 'accepted' &&
                !isset($trace->value[3]),
            'A partially accepted transport batch reports only confirmed deliveries',
        );
    }
}

async function application_bus_enqueue_events(Connection $db): Awaitable<void> {
    $app = \App\application($db);
    $bus = $app->service<Dispatcher>();
    $lane = 'enqueue-bus-'.SecureRandom\string(12, 'abcdef0123456789');
    $trace = new Ref<vec<JobQueued>>(vec[]);
    $app->service<WorkerEvents>()
        ->dispatcher
        ->listen(async $event ==> {
            if ($event is JobQueued) $trace->value[] = $event;
        });
    $command = (string $message) ==> new QueuedCommand(
        shape('name' => 'announce', 'payload' => $message, 'delay' => 600),
        'database',
        $lane,
    );
    try {
        $id = await $db->transaction(async $_ ==> {
            $result = await $bus->dispatch($command('direct'));
            await $bus->bulk(
                vec[$command('bulk first'), $command('bulk second')],
            );
            invariant(
                C\is_empty($trace->value),
                'Ambient SQL bus dispatch still waits for acceptance',
            );
            return ($result['job_id'] ?? null) as string;
        });
        $payloads = Vec\map($trace->value, $event ==> $event->payload());
        invariant(
            $trace->value[0]->id === $id &&
                $payloads === vec['direct', 'bulk first', 'bulk second'],
            'The shared application dispatcher reports single and bulk jobs after commit',
        );
    } finally {
        await $app->service<QueueConnections>()
            ->open($db, 'database', $lane)
            ->clear();
    }
}
