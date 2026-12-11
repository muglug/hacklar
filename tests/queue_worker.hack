namespace Hacklar\Test;

use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Illuminate\Queue\{Worker, WorkerOptions, WorkerStopReason};
use type Illuminate\Queue\Events\{
    Looping,
    WorkerInterrupted,
    WorkerPausing,
    WorkerResuming,
    WorkerStopping,
};
use type Hacklar\WorkerEvents;

<<__EntryPoint>>
async function queue_worker_test(): Awaitable<void> {
    await queue_worker_lane_contract();
    await queue_worker_controls_contract();
    await queue_worker_concurrency_contract();
    await queue_worker_stop_contract();
    await queue_worker_signals_contract();
    echo "Queue worker OK\n";
}

async function queue_worker_lane_contract(): Awaitable<void> {
    $attempts = new Ref<vec<string>>(vec[]);
    $worker = queue_worker_without_controls();
    $once = new WorkerOptions(
        'default',
        vec[],
        128,
        null,
        0.5,
        null,
        false,
        false,
        0,
        1,
        0,
        0,
        4,
        true,
    );
    await $worker->daemon(
        'database',
        dict[
            'empty' => async () ==> {
                $attempts->value[] = 'empty';
                return false;
            },
            'priority' => async () ==> {
                $attempts->value[] = 'priority';
                return true;
            },
            'later' => async () ==> {
                $attempts->value[] = 'later';
                return true;
            },
        ],
        $once,
        () ==> true,
        unexpected_worker_pause<>,
    );
    invariant(
        $attempts->value === vec['empty', 'priority'],
        'One-shot work claims one job in lane order without reaching lower lanes',
    );

    $drain = new WorkerOptions(
        'default',
        vec[],
        128,
        null,
        0.5,
        null,
        false,
        true,
        0,
        1,
    );
    $calls = new Ref(0);
    await $worker->daemon(
        'database',
        dict[
            'once' => async () ==> {
                $calls->value++;
                return $calls->value === 1;
            },
        ],
        $drain,
        () ==> true,
        unexpected_worker_pause<>,
    );
    invariant($calls->value === 2, 'Drain exits at the first empty pass');

    foreach (vec[$once, $drain] as $options) {
        try {
            await $worker->daemon(
                'database',
                dict[
                    'fail' => async () ==> {
                        throw new \DomainException('delivery failed');
                    },
                ],
                $options,
                () ==> true,
                unexpected_worker_pause<>,
            );
            invariant_violation('The worker swallowed a one-shot failure');
        } catch (\DomainException $error) {
            invariant(
                $error->getMessage() === 'delivery failed',
                'One-shot and drain modes propagate job errors',
            );
        }
    }
}

async function queue_worker_controls_contract(): Awaitable<void> {
    $paused = new Ref(true);
    $maintenance = new Ref(true);
    $checks = new Ref<vec<?string>>(vec[]);
    $sleeps = new Ref<vec<int>>(vec[]);
    $attempts = new Ref<vec<string>>(vec[]);
    $worker = new Worker(
        () ==> $maintenance->value,
        async ($connection, $name) ==> {
            invariant(
                $connection === 'database',
                'Pause reads use the connection',
            );
            $checks->value[] = $name;
            return $name is null ? $paused->value : $name === 'blocked';
        },
        async ($_connection, $_name) ==> null,
    );

    await $worker->daemon(
        'database',
        dict[
            'blocked' => async () ==> {
                $attempts->value[] = 'blocked';
                return true;
            },
            'ready' => async () ==> {
                $attempts->value[] = 'ready';
                return true;
            },
        ],
        new WorkerOptions(
            'default',
            vec[],
            128,
            null,
            0.5,
            null,
            false,
            false,
            1,
            1,
        ),
        () ==> true,
        async $milliseconds ==> {
            $sleeps->value[] = $milliseconds;
            if ($paused->value) $paused->value = false;
            else $maintenance->value = false;
        },
    );

    invariant(
        $checks->value === vec[null, null, null, 'blocked', 'ready'] &&
            $sleeps->value === vec[500, 500] &&
            $attempts->value === vec['ready'],
        'Global pause and maintenance skip reservations before checking individual lanes',
    );
}

async function queue_worker_concurrency_contract(): Awaitable<void> {
    $active = new Ref(0);
    $startedAtWidths = new Ref<vec<int>>(vec[]);
    await queue_worker_without_controls()->daemon(
        'database',
        dict[
            'jobs' => async () ==> {
                $active->value++;
                $startedAtWidths->value[] = $active->value;
                await \HH\Asio\usleep(1000);
                $active->value--;
                return true;
            },
        ],
        new WorkerOptions(
            'default',
            vec[],
            128,
            null,
            0.5,
            null,
            false,
            false,
            4,
            1,
            0,
            0,
            3,
        ),
        () ==> C\count($startedAtWidths->value) < 10,
        unexpected_worker_pause<>,
    );
    invariant(
        $startedAtWidths->value === vec[1, 2, 3, 1] && $active->value === 0,
        'The final concurrent wave honors the remaining job budget',
    );

    $generation = new Ref('first');
    $completed = new Ref(0);
    $scopes = new Ref<vec<?string>>(vec[]);
    $worker = new Worker(
        () ==> false,
        async ($_connection, $_name) ==> false,
        async ($connection, $name) ==> {
            invariant(
                $connection === 'database',
                'Restart reads use the connection',
            );
            $scopes->value[] = $name;
            return $name === 'secondary' ? $generation->value : null;
        },
    );
    await $worker->daemon(
        'database',
        dict[
            'priority' => async () ==> {
                $generation->value = 'next';
                await \HH\Asio\usleep(1000);
                $completed->value++;
                return true;
            },
            'secondary' => async () ==> false,
        ],
        new WorkerOptions(
            'default',
            vec[],
            128,
            null,
            0.5,
            null,
            false,
            false,
            0,
            1,
            0,
            0,
            2,
        ),
        () ==> $completed->value < 4,
        unexpected_worker_pause<>,
    );
    invariant(
        $completed->value === 2 &&
            $scopes->value ===
                vec[
                    null,
                    'priority',
                    'secondary',
                    null,
                    'priority',
                    'secondary',
                ],
        'A restart from any selected lane stops after the in-flight wave finishes',
    );
}

async function queue_worker_stop_contract(): Awaitable<void> {
    $calls = new Ref(0);
    await queue_worker_without_controls()->daemon(
        'database',
        dict[
            'only' => async () ==> {
                $calls->value++;
                return true;
            },
        ],
        new WorkerOptions(
            'default',
            vec[],
            128,
            null,
            0.5,
            null,
            false,
            false,
            0,
            1,
        ),
        () ==> $calls->value < 2,
        unexpected_worker_pause<>,
        (float)\microtime(true) - 2.0,
    );
    invariant(
        $calls->value === 1,
        'A live worker finishes the current pass after its time limit',
    );

    $active = new Ref(true);
    $sleep = new Ref(0);
    $generation = new Ref('initial');
    $generationReads = new Ref(0);
    $worker = new Worker(
        () ==> false,
        async ($_connection, $_name) ==> false,
        async ($_connection, $name) ==> {
            $generationReads->value++;
            return $name is null ? $generation->value : null;
        },
    );
    await $worker->daemon(
        'database',
        dict['idle' => async () ==> false],
        new WorkerOptions(
            'default',
            vec[],
            128,
            null,
            5,
            null,
            false,
            false,
            0,
            2,
        ),
        () ==> $active->value,
        async $milliseconds ==> {
            $sleep->value = $milliseconds;
            if ($generation->value === 'changed') $active->value = false;
            $generation->value = 'changed';
        },
    );
    invariant(
        $sleep->value <= 2000 &&
            $sleep->value > 0 &&
            $generationReads->value === 4 &&
            $active->value,
        'Idle sleep is bounded by the deadline and checks a global restart after waking',
    );
}

async function queue_worker_signals_contract(): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $observed = new Ref<vec<string>>(vec[]);
    $interrupted = new Ref<vec<WorkerInterrupted>>(vec[]);
    $stops = new Ref<vec<WorkerStopping>>(vec[]);
    $events->listen(async $event ==> {
        if ($event is Looping) {
            $observed->value[] = 'looping';
        } else if ($event is WorkerPausing) {
            invariant(
                $event->connectionName === 'database' &&
                    $event->queue === 'signals' &&
                    $event->workerOptions?->sleep === 0,
                'Pausing identifies the worker',
            );
            $observed->value[] = 'pausing';
        } else if ($event is WorkerResuming) {
            invariant(
                $event->connectionName === 'database' &&
                    $event->queue === 'signals' &&
                    $event->workerOptions?->sleep === 0,
                'Resuming identifies the worker',
            );
            $observed->value[] = 'resuming';
        } else if ($event is WorkerInterrupted) {
            invariant(
                $event->connectionName === 'database' &&
                    $event->queue === 'signals' &&
                    $event->workerOptions is nonnull,
                'Interruption identifies the worker',
            );
            $observed->value[] = 'interrupted';
            $interrupted->value[] = $event;
        } else if ($event is WorkerStopping) {
            $observed->value[] = 'stopping';
            $stops->value[] = $event;
        }
    });
    $worker = new Worker(
        () ==> false,
        async ($_connection, $_name) ==> false,
        async ($_connection, $_name) ==> null,
        $events,
    );
    $jobs = new Ref(0);
    $pauses = new Ref<vec<int>>(vec[]);
    $status = await $worker->daemon(
        'database',
        dict[
            'signals' => async () ==> {
                $jobs->value++;
                if ($jobs->value === 1) {
                    await queue_worker_signal(\SIGUSR2, () ==> $worker->paused);
                } else {
                    await queue_worker_signal(
                        \SIGINT,
                        () ==> $worker->shouldQuit,
                    );
                }
                return true;
            },
        ],
        new WorkerOptions('default', vec[], 128, null, 0, null),
        () ==> true,
        async $milliseconds ==> {
            invariant($worker->paused, 'Only a paused worker sleeps here');
            $pauses->value[] = $milliseconds;
            if (C\count($pauses->value) === 2)
                await queue_worker_signal(\SIGUSR1, () ==> !$worker->paused);
        },
    );
    invariant(C\count($stops->value) === 1, 'The worker stops once');
    $stop = $stops->value[0];
    invariant(
        $status === Worker::EXIT_SUCCESS &&
            $jobs->value === 2 &&
            $pauses->value === vec[1000, 1000] &&
            $observed->value ===
                vec[
                    'looping',
                    'pausing',
                    'resuming',
                    'looping',
                    'interrupted',
                    'stopping',
                ] &&
            $interrupted->value[0]->signal === \SIGINT &&
            $stop->reason === WorkerStopReason::Interrupted &&
            $stop->jobsProcessed === 2,
        'SIGUSR2 pauses polling without Looping, SIGUSR1 resumes, and SIGINT interrupts',
    );

    $worker->shouldQuit = false;
    $observed->value = vec[];
    $hooks = new Ref(0);
    $status = await $worker->daemon(
        'database',
        dict['signals' => async () ==> false],
        new WorkerOptions('default', vec[], 128, null, 5, null),
        () ==> $hooks->value === 0,
        async $_milliseconds ==> {
            await queue_worker_signal(\SIGTERM, () ==> $hooks->value === 1);
        },
        null,
        () ==> {
            $hooks->value++;
        },
    );
    invariant(
        $status === Worker::EXIT_SUCCESS &&
            $hooks->value === 1 &&
            $observed->value === vec['looping', 'interrupted', 'stopping'] &&
            C\lastx($interrupted->value)->signal === \SIGTERM &&
            C\lastx($stops->value)->reason === WorkerStopReason::Interrupted,
        'SIGTERM interrupts the worker and notifies its host before stopping',
    );

    $worker->paused = true;
    \posix_kill(\posix_getpid(), \SIGUSR1);
    \pcntl_signal_dispatch();
    invariant(
        $worker->paused,
        'The daemon restores default handlers for the worker signals',
    );
}

async function queue_worker_signal(
    int $signal,
    (function(): bool) $observed,
): Awaitable<void> {
    invariant(\posix_kill(\posix_getpid(), $signal), 'Cannot signal worker');
    for ($i = 0; $i < 200; $i++) {
        \pcntl_signal_dispatch();
        if ($observed()) return;
        await \HH\Asio\usleep(5000);
    }
    invariant_violation('The worker did not observe signal %d', $signal);
}

function queue_worker_without_controls(): Worker {
    return new Worker(
        () ==> false,
        async ($_connection, $_name) ==> false,
        async ($_connection, $_name) ==> null,
    );
}

function unexpected_worker_pause(int $milliseconds): Awaitable<void> {
    invariant_violation('Unexpected worker idle sleep of %d ms', $milliseconds);
}
