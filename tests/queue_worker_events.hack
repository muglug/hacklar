namespace Lara\Test;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Illuminate\Queue\{
    Worker,
    WorkerEvent,
    WorkerOptions,
    WorkerStopReason,
};
use type Illuminate\Queue\Events\{
    WorkerIdle,
    WorkerQueuePaused,
    WorkerQueueResumed,
    WorkerStarting,
    WorkerStopping,
};
use type Lara\{TaskCancelled, WorkerEvents};

<<__EntryPoint>>
async function queue_worker_events_test(): Awaitable<void> {
    await worker_lane_event_contract();
    await worker_completion_event_contract();
    await worker_stop_event_contract();
    echo "Queue worker lifecycle events OK\n";
}

async function worker_lane_event_contract(): Awaitable<void> {
    $services = new \Illuminate\Container\Container();
    $services->instance<WorkerEvents>(new WorkerEvents());
    $events = $services->get<WorkerEvents>()->dispatcher;
    $observed = new Ref<vec<WorkerEvent>>(vec[]);
    $events->listen(async $event ==> {
        if ($event is WorkerStarting) {
            $event->workerOptions->once = true;
            throw new \RuntimeException('Test worker listener failure');
        }
    });
    $events->listen(async $event ==> {
        $observed->value[] = $event;
    });

    $paused = new Ref(true);
    $worker = new Worker(
        () ==> false,
        async ($_connection, $name) ==> $name === 'priority' && $paused->value,
        async ($_connection, $_name) ==> null,
        $events,
    );
    $sleeps = new Ref<vec<int>>(vec[]);
    $status = await $worker->daemon(
        'database',
        dict[
            'priority' => async () ==> true,
            'fallback' => async () ==> false,
        ],
        new WorkerOptions(0.5, false, 1, 5),
        () ==> true,
        async $milliseconds ==> {
            $sleeps->value[] = $milliseconds;
            $paused->value = false;
        },
    );

    invariant(
        C\count($observed->value) === 5,
        'Emit events once per transition',
    );
    $starting = $observed->value[0] as WorkerStarting;
    $pausing = $observed->value[1] as WorkerQueuePaused;
    $idle = $observed->value[2] as WorkerIdle;
    $resuming = $observed->value[3] as WorkerQueueResumed;
    $stopping = $observed->value[4] as WorkerStopping;
    invariant(
        $starting->connectionName === 'database' &&
            $starting->queue === 'priority,fallback' &&
            $pausing->connectionName === 'database' &&
            $pausing->queue === 'priority' &&
            $idle->connectionName === 'database' &&
            $idle->queue === 'priority,fallback' &&
            !$idle->workerOptions->once &&
            $resuming->connectionName === 'database' &&
            $resuming->queue === 'priority' &&
            $sleeps->value === vec[500],
        'Start, lane pause, idle, lane resume and stop preserve their execution order',
    );
    $memory = $stopping->memoryUsage;
    invariant(
        $status === Worker::EXIT_SUCCESS &&
            $stopping->status === $status &&
            $stopping->workerOptions?->maxJobs === 1 &&
            $stopping->connectionName === 'database' &&
            $stopping->queue === 'priority,fallback' &&
            $stopping->reason === WorkerStopReason::MaxJobsExceeded &&
            $stopping->jobsProcessed === 1 &&
            $stopping->lastJobProcessedAt is nonnull &&
            $memory is nonnull &&
            $memory > 0,
        'A failing listener leaves live options, status, and completion reporting intact',
    );
}

async function worker_completion_event_contract(): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $stopped = new Ref<?WorkerStopping>(null);
    $events->listen(async $event ==> {
        if ($event is WorkerStopping) $stopped->value = $event;
    });
    $generation = new Ref('initial');
    $claims = new Ref(0);
    $emptyAt = new Ref<?float>(null);
    $worker = new Worker(
        () ==> false,
        async ($_connection, $_name) ==> false,
        async ($_connection, $name) ==>
            $name is null ? $generation->value : null,
        $events,
    );
    $status = await $worker->daemon(
        'database',
        dict[
            'priority' => async () ==> {
                $claims->value++;
                if ($claims->value === 1) {
                    await \HH\Asio\usleep(1000);
                    $generation->value = 'restarted';
                    return true;
                }

                await \HH\Asio\usleep(50000);
                $emptyAt->value = (float)\microtime(true);
                return false;
            },
        ],
        new WorkerOptions(0.5, false, 0, 5, 2),
        () ==> $claims->value < 4,
        unexpected_worker_pause<>,
    );
    $event = $stopped->value as nonnull;
    $lastDelivery = $event->lastJobProcessedAt;
    $empty = $emptyAt->value;
    invariant(
        $status === Worker::EXIT_SUCCESS &&
            $event->reason === WorkerStopReason::ReceivedRestartSignal &&
            $claims->value === 2 &&
            $event->jobsProcessed === 1 &&
            $lastDelivery is nonnull &&
            $empty is nonnull &&
            $lastDelivery < $empty,
        'A later empty concurrent poll neither counts as a delivery nor changes its time',
    );
}

async function worker_stop_event_contract(): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $stopped = new Ref<vec<WorkerStopping>>(vec[]);
    $events->listen(async $event ==> {
        if ($event is WorkerStopping) $stopped->value[] = $event;
    });
    $worker = new Worker(
        () ==> false,
        async ($_connection, $_name) ==> false,
        async ($_connection, $_name) ==> null,
        $events,
    );
    $empty = dict['empty' => async () ==> false];
    await $worker->daemon(
        'database',
        $empty,
        new WorkerOptions(0.5, true),
        () ==> true,
        unexpected_worker_pause<>,
    );
    await $worker->daemon(
        'database',
        $empty,
        new WorkerOptions(0.5, false, 0, 1),
        () ==> true,
        unexpected_worker_pause<>,
        (float)\microtime(true) - 2,
    );
    $running = new Ref(true);
    $status = await $worker->daemon(
        'database',
        $empty,
        new WorkerOptions(),
        () ==> $running->value,
        async $_milliseconds ==> {
            $running->value = false;
            throw new TaskCancelled();
        },
    );
    $drained = C\firstx($stopped->value);
    $reasons = Vec\map($stopped->value, $event ==> $event->reason);
    invariant(
        $status === Worker::EXIT_SUCCESS &&
            $reasons ===
                vec[
                    WorkerStopReason::QueueEmpty,
                    WorkerStopReason::MaxTimeExceeded,
                    WorkerStopReason::Interrupted,
                ] &&
            $drained->jobsProcessed === 0 &&
            $drained->lastJobProcessedAt is null,
        'Empty, deadline and cooperative shutdown each report a distinct reason',
    );

    $manual = await $worker->stop(
        Worker::EXIT_ERROR,
        null,
        WorkerStopReason::TimedOut,
    );
    $last = C\lastx($stopped->value);
    invariant(
        $manual === Worker::EXIT_ERROR &&
            $last->status === $manual &&
            $last->reason === WorkerStopReason::TimedOut &&
            $last->jobsProcessed is null &&
            $last->lastJobProcessedAt is null,
        'An explicit stop exposes its status without changing the process',
    );
}
