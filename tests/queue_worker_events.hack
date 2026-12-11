namespace Hacklar\Test;

use namespace HH\Lib\{C, Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Queue\{
    QueueManager,
    QueuePauseEvent,
    Worker,
    WorkerEvent,
    WorkerOptions,
    WorkerStopReason,
};
use type Illuminate\Queue\Events\{
    JobExceptionOccurred,
    JobFailed,
    JobProcessed,
    JobProcessing,
    Looping,
    QueuePaused,
    QueueResumed,
    QueuesPaused,
    QueuesResumed,
    WorkerIdle,
    WorkerQueuePaused,
    WorkerQueueResumed,
    WorkerStarting,
    WorkerStopping,
};
use type Hacklar\{
    Clock,
    EventDecision,
    QueueConnections,
    QueuePauseEvents,
    QueuePauseState,
    Sql,
    WorkerEvents,
};
use type Laravel\Feature\FeatureFlags;
use type Laravel\Task\TaskCancelled;

<<__EntryPoint>>
async function queue_worker_events_test(): Awaitable<void> {
    await worker_lane_event_contract();
    await worker_loop_gate_contract();
    await worker_one_shot_event_contract();
    await worker_completion_event_contract();
    await worker_stop_event_contract();
    await worker_idle_limit_event_contract();
    await worker_idle_limit_resets_on_delivery();
    await worker_operating_limits_contract();
    await worker_memory_cli_contract();
    await queue_pause_manager_contract();
    await queue_manager_worker_hooks();
    echo "Queue worker lifecycle events OK\n";
}

async function queue_manager_worker_hooks(): Awaitable<void> {
    $manager = new QueueManager();
    $unconfigured = false;
    try {
        $manager->before(async $_ ==> {});
    } catch (\LogicException $_) {
        $unconfigured = true;
    }
    $events = (new WorkerEvents())->dispatcher;
    $seen = new Ref(vec[]);
    $manager->useWorkerEvents($events)
        ->before(async $event ==> {
            $seen->value[] = 'before '.$event->job['name'];
        });
    $manager->after(async $event ==> {
        $seen->value[] = 'after '.$event->job['name'];
    });
    $manager->exceptionOccurred(async $event ==> {
        $seen->value[] = 'exception '.$event->exception->getMessage();
    });
    $manager->failing(async $event ==> {
        $seen->value[] = 'failing '.$event->exception->getMessage();
    });
    $manager->looping(async $event ==> {
        $seen->value[] = 'looping '.$event->queue;
    });
    $manager->starting(async $event ==> {
        $seen->value[] = 'starting '.$event->connectionName;
    });
    $manager->stopping(async $event ==> {
        $seen->value[] = 'stopping '.$event->status;
    });
    $job = shape(
        'id' => '1',
        'name' => 'Ping',
        'queue' => 'default',
        'attempts' => 1,
    );
    $error = new \RuntimeException('boom');
    $options = new WorkerOptions(
        'default',
        vec[],
        128,
        null,
        0,
        null,
        false,
        false,
        1,
    );
    await $events->dispatch(
        new WorkerStarting('database', 'default', $options),
    );
    await $events->dispatch(new Looping('database', 'default'));
    await $events->dispatch(new JobProcessing('database', $job));
    await $events->dispatch(new JobProcessed('database', $job));
    await $events->dispatch(new JobExceptionOccurred('database', $job, $error));
    await $events->dispatch(new JobFailed('database', $job, $error));
    await $events->dispatch(new WorkerStopping(0));
    invariant(
        $unconfigured &&
            $seen->value ===
                vec[
                    'starting database',
                    'looping default',
                    'before Ping',
                    'after Ping',
                    'exception boom',
                    'failing boom',
                    'stopping 0',
                ],
        'Queue manager hooks listen for their worker event only',
    );
}

async function queue_pause_manager_contract(): Awaitable<void> {
    $db = await (
        \App\setting('DB_CONNECTION', 'sqlite') === 'mysql'
            ? \App\connect()
            : \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:')
    );
    try {
        await $db->execute(Sql::raw(
            'CREATE TEMPORARY TABLE lara_features (id CHAR(64) PRIMARY KEY, enabled INTEGER NOT NULL, contents TEXT)',
        ));
        $clock = new Clock('UTC', 100);
        $app = \App\application($db);
        $registry = $app->get<QueueConnections>();
        $manager = $app->get<QueueManager>();
        invariant(
            \spl_object_hash($manager) ===
                \spl_object_hash($registry->manager()),
            'The application configures the same queue manager used by transport selection',
        );
        $signals = $app->get<QueuePauseEvents>();
        $observed = new Ref<vec<QueuePauseEvent>>(vec[]);
        $signals->dispatcher->listen(async $event ==> {
            $observed->value[] = $event;
        });
        $manager = $manager->usePauseState(
            new QueuePauseState($db, $clock),
            $signals->dispatcher,
        );
        $legacy = new FeatureFlags($db);
        await $legacy->set('system.queue.paused', true, 'database:legacy');

        await $manager->pauseFor('database', 'legacy', 5);
        $legacyPaused =
            await $legacy->enabled('system.queue.paused', 'database:legacy');
        $timedPaused = await $manager->isPaused('database', 'legacy');
        $otherConnection = await $manager->isPaused('redis', 'legacy');
        invariant(
            !$legacyPaused && $timedPaused && !$otherConnection,
            'A timed replacement is scoped and legacy workers do not treat the deadline as permanent',
        );
        $timed = $observed->value[0] as QueuePaused;
        invariant(
            $timed->connection === 'database' &&
                $timed->queue === 'legacy' &&
                $timed->ttl === 5,
            'The pause event preserves the requested connection, queue and duration',
        );

        $clock->advance(5);
        $expired = await $manager->isPaused('database', 'legacy');
        await $manager->pauseFor('database', 'fast', new \DateInterval('PT4S'));
        await $manager->pause('database', 'slow');
        $legacySlow =
            await $legacy->enabled('system.queue.paused', 'database:slow');
        $queues = vec['slow', 'untouched', 'fast', 'slow'];
        $selected = await $manager->getPausedQueues('database', $queues);
        invariant(
            !$expired &&
                $legacySlow &&
                $selected === vec['slow', 'fast', 'slow'],
            'Expiry uses the exact boundary, permanent signals stay compatible, and batch selection preserves order',
        );

        await $manager->pauseAll();
        $all = await $manager->getPausedQueues('database', $queues);
        await $manager->resume('database', 'fast');
        $stillGlobal = await $manager->isPaused('database', 'fast');
        await $manager->resumeAll();
        $local = await $manager->getPausedQueues('database', $queues);
        $recorded = $observed->value;
        $resumed = $recorded[4] as QueueResumed;
        invariant(
            $all === $queues &&
                $stillGlobal &&
                $local === vec['slow', 'slow'] &&
                $recorded[3] is QueuesPaused &&
                $resumed->connection === 'database' &&
                $resumed->queue === 'fast' &&
                $recorded[5] is QueuesResumed,
            'Global pause overrides lanes and global resume keeps individual pauses',
        );

        await $manager->pauseFor('database', 'rolling', 10);
        await $legacy->forget('system.queue.paused', 'database:rolling');
        $legacyResumed = await $manager->isPaused('database', 'rolling');
        invariant(
            !$legacyResumed,
            'A legacy resume also clears a timed pause for new workers',
        );

        $total = C\count($observed->value);
        try {
            await $db->transaction(async $_tx ==> {
                await $manager->pause('database', 'rollback');
                throw new \RuntimeException('Drained test transaction');
            });
            invariant_violation('Expected the pause transaction to roll back');
        } catch (\RuntimeException $error) {
            invariant(
                $error->getMessage() === 'Drained test transaction',
                'The original transaction exception propagates',
            );
        }
        $rolledBack = await $manager->isPaused('database', 'rollback');
        invariant(
            !$rolledBack && C\count($observed->value) === $total,
            'Rolled-back pauses leave neither state nor events',
        );
        await $db->transaction($_tx ==> $manager->pause('database', 'commit'));
        $committed = await $manager->isPaused('database', 'commit');
        invariant(
            $committed && C\count($observed->value) === $total + 1,
            'Committed pauses emit their event after the database commits',
        );

        $preserved = $clock->now()->add(new \DateInterval('PT3S'));
        await $manager->pauseFor('database', 'worker', $preserved);
        $lifecycle = new Ref<vec<WorkerEvent>>(vec[]);
        $events = (new WorkerEvents())->dispatcher;
        $events->listen(async $event ==> {
            if ($event is WorkerQueuePaused || $event is WorkerQueueResumed)
                $lifecycle->value[] = $event;
        });
        $worker = new Worker(
            () ==> false,
            ($connection, $queue) ==> $manager->isPaused($connection, $queue),
            async ($_, $_lane) ==> null,
            $events,
            ($connection, $lanes) ==>
                $manager->getPausedQueues($connection, $lanes),
        );
        $work = new Ref(0);
        await $worker->daemon(
            'database',
            dict[
                'worker' => async () ==> {
                    $work->value++;
                    return true;
                },
            ],
            new WorkerOptions(
                'default',
                vec[],
                128,
                null,
                0,
                null,
                false,
                false,
                1,
            ),
            () ==> true,
            async $_milliseconds ==> $clock->advance(3),
        );
        $transitions = $lifecycle->value;
        invariant(
            $work->value === 1 &&
                C\count($transitions) === 2 &&
                $transitions[0] is WorkerQueuePaused &&
                $transitions[1] is WorkerQueueResumed,
            'The worker observes both transitions as a timed pause expires',
        );
    } finally {
        await $db->close();
    }
}

async function worker_operating_limits_contract(): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $stops = new Ref<vec<WorkerStopping>>(vec[]);
    $events->listen(async $event ==> {
        if ($event is WorkerStopping) $stops->value[] = $event;
    });
    $generation = new Ref('initial');
    $worker = new Worker(
        () ==> true,
        async ($_connection, $name) ==> $name === 'paused',
        async ($_connection, $_name) ==> $generation->value,
        $events,
    );
    $sleeps = new Ref<vec<int>>(vec[]);
    $deliveries = new Ref(0);
    $queues = dict[
        'paused' => async () ==> {
            invariant_violation('Force must respect paused queues');
        },
        'ready' => async () ==> {
            $deliveries->value++;
            return true;
        },
    ];
    $status = await $worker->daemon(
        'database',
        $queues,
        new WorkerOptions(
            'default',
            vec[],
            0,
            null,
            0,
            null,
            true,
            false,
            2,
            0,
            0.25,
            0,
            2,
        ),
        () ==> true,
        async $milliseconds ==> {
            $generation->value = 'restart';
            $sleeps->value[] = $milliseconds;
        },
    );
    invariant(
        $status === Worker::EXIT_SUCCESS &&
            $deliveries->value === 2 &&
            $sleeps->value === vec[250] &&
            C\lastx($stops->value)->reason ===
                WorkerStopReason::ReceivedRestartSignal,
        'A forced worker rests once after the concurrent wave and checks restart before its job limit',
    );

    $allocation = Str\repeat('x', 2097152);
    $status = await $worker->daemon(
        'database',
        dict[
            'ready' => async () ==> {
                invariant(
                    Str\length($allocation) > 1048576,
                    'Keep test memory allocated during the worker check',
                );
                $generation->value = 'changed again';
                return true;
            },
        ],
        new WorkerOptions('default', vec[], 1, null, 0, null, true, false, 1),
        () ==> true,
        unexpected_worker_pause<>,
    );
    $stop = C\lastx($stops->value);
    invariant(
        $status === Worker::EXIT_MEMORY_LIMIT &&
            $stop->status === $status &&
            $stop->reason === WorkerStopReason::MaxMemoryExceeded &&
            $stop->jobsProcessed === 1 &&
            ($stop->memoryUsage ?? 0) >= 1,
        'The memory limit wins over restart and job limits after a delivery',
    );
}

async function worker_memory_cli_contract(): Awaitable<void> {
    $db =
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    $previous = \ini_set('memory_limit', '128M');
    $allocation = Str\repeat('x', 2097152);
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations($db->dialect()),
        );
        await \Hacklar\Test\Support\artisan(
            \App\commands($db),
            vec[
                'queue:work',
                '--connection=database',
                '--stop-when-empty',
                '--memory=0.5%',
            ],
        )
            ->assertExitCode(Worker::EXIT_MEMORY_LIMIT)
            ->expectsOutputToContain('Queue worker exceeded its memory limit')
            ->run();
        invariant(
            Str\length($allocation) > 1048576,
            'Keep test memory allocated until command shutdown',
        );
    } finally {
        if ($previous is string) \ini_set('memory_limit', $previous);
        await $db->close();
    }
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
            5,
        ),
        () ==> true,
        async $milliseconds ==> {
            $sleeps->value[] = $milliseconds;
            $paused->value = false;
        },
    );

    invariant(
        C\count($observed->value) === 7,
        'Emit events once per transition',
    );
    $starting = $observed->value[0] as WorkerStarting;
    $polling = $observed->value[1] as Looping;
    $pausing = $observed->value[2] as WorkerQueuePaused;
    $idle = $observed->value[3] as WorkerIdle;
    $repolling = $observed->value[4] as Looping;
    $resuming = $observed->value[5] as WorkerQueueResumed;
    $stopping = $observed->value[6] as WorkerStopping;
    invariant(
        $starting->connectionName === 'database' &&
            $starting->queue === 'priority,fallback' &&
            $polling->connectionName === 'database' &&
            $polling->queue === 'priority,fallback' &&
            $repolling->workerOptions?->once === false &&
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

async function worker_loop_gate_contract(): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $calls = new Ref<vec<string>>(vec[]);
    $allowWork = new Ref(false);
    $events->listen(async $event ==> {
        if (!($event is Looping)) return null;
        $calls->value[] = 'gate';
        return $allowWork->value ? null : EventDecision::veto();
    });
    $events->listen(async $event ==> {
        if ($event is Looping) $calls->value[] = 'observer';
    });
    $worker = new Worker(
        () ==> false,
        async ($_connection, $queue) ==> {
            if ($queue is nonnull) $calls->value[] = 'queue state';
            return false;
        },
        async ($_connection, $_queue) ==> null,
        $events,
    );
    await $worker->daemon(
        'database',
        dict[
            'default' => async () ==> {
                $calls->value[] = 'delivery';
                return true;
            },
        ],
        new WorkerOptions(
            'default',
            vec[],
            128,
            null,
            0.25,
            null,
            false,
            false,
            1,
            5,
        ),
        () ==> true,
        async $milliseconds ==> {
            invariant($milliseconds === 250, 'Vetoed polls use the idle delay');
            $calls->value[] = 'sleep';
            $allowWork->value = true;
        },
    );
    invariant(
        $calls->value ===
            vec['gate', 'sleep', 'gate', 'observer', 'queue state', 'delivery'],
        'A looping veto stops later listeners and skips the poll before claiming work',
    );
}

async function worker_one_shot_event_contract(): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $observed = new Ref<vec<WorkerEvent>>(vec[]);
    $attempts = new Ref<vec<string>>(vec[]);
    $sleeps = new Ref<vec<int>>(vec[]);
    $maintenance = new Ref(false);
    $events->listen(async $event ==> {
        $observed->value[] = $event;
    });
    $worker = new Worker(
        () ==> $maintenance->value,
        async ($_connection, $queue) ==> $queue === 'paused',
        async ($_connection, $_queue) ==> {
            invariant_violation('A single run does not sample restart state');
        },
        $events,
    );
    $options = new WorkerOptions(
        'default',
        vec[],
        128,
        null,
        0.25,
        null,
        false,
        false,
        0,
        0,
        0,
        0,
        3,
    );
    $queues = dict[
        'paused' => async () ==> {
            invariant_violation('Paused work must not be reserved');
        },
        'empty' => async () ==> {
            $attempts->value[] = 'empty';
            return false;
        },
        'ready' => async () ==> {
            $attempts->value[] = 'ready';
            return true;
        },
        'later' => async () ==> {
            invariant_violation('A successful reservation ends the single run');
        },
    ];
    await $worker->runNextJob(
        'database',
        $queues,
        $options,
        null,
        unexpected_worker_pause<>,
    );
    $pause = async (int $milliseconds) ==> {
        $sleeps->value[] = $milliseconds;
    };
    await $worker->runNextJob(
        'database',
        dict['empty' => $queues['empty']],
        $options,
        null,
        $pause,
    );
    $maintenance->value = true;
    await $worker->runNextJob('database', $queues, $options, null, $pause);
    invariant(
        $attempts->value === vec['empty', 'ready', 'empty'] &&
            $sleeps->value === vec[250, 250] &&
            C\onlyx($observed->value) is WorkerQueuePaused,
        'A single run reserves one ready job, waits when empty or blocked, and emits no daemon lifecycle events',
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
            5,
            0,
            0,
            2,
        ),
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
        new WorkerOptions('default', vec[], 128, null, 0.5, null, false, true),
        () ==> true,
        unexpected_worker_pause<>,
    );
    await $worker->daemon(
        'database',
        $empty,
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
        () ==> true,
        unexpected_worker_pause<>,
        (float)\microtime(true) - 2,
    );
    $running = new Ref(true);
    $status = await $worker->daemon(
        'database',
        $empty,
        new WorkerOptions('default', vec[], 128, null, 3, null),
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

async function worker_idle_limit_event_contract(): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $idle = new Ref(0);
    $stopped = new Ref<vec<WorkerStopping>>(vec[]);
    $events->listen(async $event ==> {
        if ($event is WorkerIdle) $idle->value++;
        if ($event is WorkerStopping) $stopped->value[] = $event;
    });
    $blocked = new Ref(false);
    $generation = new Ref('initial');
    $worker = new Worker(
        () ==> false,
        async ($_connection, $name) ==> $name is null && $blocked->value,
        async ($_connection, $name) ==>
            $name is null ? $generation->value : null,
        $events,
    );
    $polls = new Ref(0);
    $queues = dict[
        'empty' => async () ==> {
            $polls->value++;
            return false;
        },
    ];
    $sleeps = new Ref<vec<int>>(vec[]);
    $running = () ==> C\count($sleeps->value) < 4;
    $start = (float)\microtime(true) - 2.0;
    $empty = await $worker->daemon(
        'database',
        $queues,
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
            0,
            0,
            1,
        ),
        $running,
        async $milliseconds ==> {
            $sleeps->value[] = $milliseconds;
        },
        $start,
    );

    $blocked->value = true;
    $paused = await $worker->daemon(
        'database',
        $queues,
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
            1,
        ),
        $running,
        async $milliseconds ==> {
            $sleeps->value[] = $milliseconds;
        },
        $start,
    );

    $blocked->value = false;
    $restarted = await $worker->daemon(
        'database',
        $queues,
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
            1,
        ),
        $running,
        async $milliseconds ==> {
            $sleeps->value[] = $milliseconds;
            $generation->value = 'restarted';
        },
        $start,
    );

    $stopping = C\firstx($stopped->value);
    invariant(
        $empty === Worker::EXIT_SUCCESS &&
            $paused === Worker::EXIT_SUCCESS &&
            $restarted === Worker::EXIT_SUCCESS &&
            Vec\map($stopped->value, $event ==> $event->reason) ===
                vec[
                    WorkerStopReason::QueueEmptyFor,
                    WorkerStopReason::QueueEmptyFor,
                    WorkerStopReason::ReceivedRestartSignal,
                ] &&
            $stopping->workerOptions?->stopWhenEmptyFor === 1 &&
            $stopping->jobsProcessed === 0 &&
            $stopping->lastJobProcessedAt is null &&
            $idle->value === 2 &&
            $polls->value === 2 &&
            $sleeps->value === vec[500, 0, 0],
        'Empty and paused workers expire from start, with restart taking precedence over the idle deadline',
    );
}

async function worker_idle_limit_resets_on_delivery(): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $stopped = new Ref<?WorkerStopping>(null);
    $events->listen(async $event ==> {
        if ($event is WorkerStopping) $stopped->value = $event;
    });
    $polls = new Ref(0);
    $pauses = new Ref(0);
    $worker = new Worker(
        () ==> false,
        async ($_connection, $_name) ==> false,
        async ($_connection, $_name) ==> null,
        $events,
    );
    $status = await $worker->daemon(
        'database',
        dict[
            'priority' => async () ==> {
                $polls->value++;
                return $polls->value === 1;
            },
        ],
        new WorkerOptions(
            'default',
            vec[],
            128,
            null,
            0,
            null,
            false,
            false,
            0,
            5,
            0,
            1,
            2,
        ),
        () ==> $pauses->value < 3,
        async $_milliseconds ==> {
            $pauses->value++;
            if ($pauses->value === 2) await \HH\Asio\usleep(1100000);
        },
        (float)\microtime(true) - 2.0,
    );
    $event = $stopped->value as nonnull;
    $completed = $event->lastJobProcessedAt;
    invariant(
        $status === Worker::EXIT_SUCCESS &&
            $event->reason === WorkerStopReason::QueueEmptyFor &&
            $event->jobsProcessed === 1 &&
            $completed is nonnull &&
            (float)\microtime(true) - (float)$completed >= 1.0 &&
            $pauses->value === 2,
        'A completed concurrent delivery starts a new idle interval',
    );
}
