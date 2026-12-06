namespace Hacklar\Test;

use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Illuminate\Queue\{Worker, WorkerOptions};

<<__EntryPoint>>
async function queue_worker_test(): Awaitable<void> {
    await queue_worker_lane_contract();
    await queue_worker_controls_contract();
    await queue_worker_concurrency_contract();
    await queue_worker_stop_contract();
    echo "Queue worker OK\n";
}

async function queue_worker_lane_contract(): Awaitable<void> {
    $attempts = new Ref<vec<string>>(vec[]);
    $worker = queue_worker_without_controls();
    $once = new WorkerOptions(0.5, false, 0, 1, 4, true);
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

    $drain = new WorkerOptions(0.5, true, 0, 1);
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
        new WorkerOptions(0.5, false, 1, 1),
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
        new WorkerOptions(0.5, false, 4, 1, 3),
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
        new WorkerOptions(0.5, false, 0, 1, 2),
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
        new WorkerOptions(0.5, false, 0, 1),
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
        new WorkerOptions(5, false, 0, 2),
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
