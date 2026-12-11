namespace Hacklar\Test;

use namespace HH\Lib\{C, SecureRandom, Vec};
use type HH\Lib\Ref;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Queue\{
    MaxAttemptsExceededException,
    RedisQueue,
    TimeoutExceededException,
    Worker,
    WorkerOptions,
    WorkerStopReason,
};
use type Illuminate\Queue\Events\{
    JobAttempted,
    JobFailed,
    JobReleasedAfterException,
    JobTimedOut,
    WorkerStarting,
    WorkerStopping,
};
use type Hacklar\{JobQueue, Sql, WorkerEvents};

<<__EntryPoint>>
async function queue_worker_timeout_tests(): Awaitable<void> {
    $lane = 'worker-timeout-'.SecureRandom\string(12, 'abcdef0123456789');
    $redis = \App\setting('TEST_QUEUE_TIMEOUT_REDIS', '') === '1';
    $db = await \App\connect(null, ':memory:');
    try {
        await Migrator::run($db, \App\migrations($db->dialect()));
        $transport = $redis
            ? new RedisQueue(\App\redis('hacklar:test:'.$lane.':'), $lane)
            : null;
        $queue = new JobQueue($db, $transport, null, null, $lane);
        try {
            await cooperative_worker_policy(
                $queue,
                $redis ? 'redis' : 'database',
                $lane,
            );
        } finally {
            await $queue->clear();
            await $queue->forgetFailed(null, \time());
        }
        if (!$redis) {
            await overlapping_worker_timeouts($db, $lane);
            await artisan_worker_defaults($db, $lane.'-cli');
        }
    } finally {
        await $db->close();
    }
    echo "Worker timeout and retry defaults OK\n";
}

async function cooperative_worker_policy(
    JobQueue $queue,
    string $connection,
    string $lane,
): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $queue->withDeliveryEvents($events);
    $timeouts = new Ref<vec<JobTimedOut>>(vec[]);
    $failed = new Ref<vec<JobFailed>>(vec[]);
    $released = new Ref<vec<JobReleasedAfterException>>(vec[]);
    $attempts = new Ref<vec<JobAttempted>>(vec[]);
    $stops = new Ref<vec<WorkerStopping>>(vec[]);
    $events->listen(async $event ==> {
        if ($event is JobTimedOut) $timeouts->value[] = $event;
        if ($event is JobFailed) $failed->value[] = $event;
        if ($event is JobReleasedAfterException) $released->value[] = $event;
        if ($event is JobAttempted) $attempts->value[] = $event;
        if ($event is WorkerStopping) $stops->value[] = $event;
    });
    $queue->manage(
        'deadline.fixture',
        async ($attempt, $payload) ==> {
            await $attempt->pause($payload === 'fallback' ? 1200 : 1500);
        },
        $payload ==> {
            switch ($payload) {
                case 'short':
                    return shape(
                        'timeout_ms' => 30,
                        'tries' => 3,
                        'fail_on_timeout' => true,
                    );
                case 'disabled':
                    return shape('timeout_ms' => 0);
                case 'job backoff':
                    return shape('timeout_ms' => 30, 'backoff' => vec[17]);
                default:
                    return shape();
            }
        },
    );
    $worker = new Worker(
        () ==> false,
        async ($_connection, $_lane) ==> false,
        async ($_connection, $_lane) ==> null,
        $events,
    );
    $options = new WorkerOptions('default', vec[], 128, null, 0, null);
    $options->timeout = 1;
    $options->maxTries = 5;
    $options->backoff = vec[11, 23];
    $run = () ==> $worker->runNextJob(
        $connection,
        dict[$lane => () ==> $queue->workOne()],
        $options,
    );

    $short = await $queue->push('deadline.fixture', 'short');
    $drain = clone $options;
    $drain->stopWhenEmpty = true;
    await expect_worker_timeout(async () ==> {
        await $worker->daemon(
            $connection,
            dict[$lane => () ==> $queue->workOne()],
            $drain,
            () ==> true,
            async $_ ==> {},
        );
    });
    $event = C\firstx($timeouts->value);
    invariant(
        $event->connectionName === $connection &&
            $event->job['id'] === $short &&
            $event->timeout === 0.03 &&
            C\count($failed->value) === 1 &&
            C\is_empty($released->value) &&
            C\lastx($attempts->value)->exception is TimeoutExceededException,
        'Per-job timeout wins and fail-on-timeout exhausts the delivery immediately',
    );
    $entry = await $queue->failedJobs()->find($short);
    invariant(
        $entry?->attempts === 1,
        'No retry follows a fail-on-timeout attempt',
    );
    $stop = C\firstx($stops->value);
    invariant(
        $stop->status === Worker::EXIT_ERROR &&
            $stop->reason === WorkerStopReason::TimedOut,
        'A draining worker that exits on a timeout reports its stop reason',
    );

    $normal = await $queue->push('deadline.fixture', 'fallback');
    await expect_worker_timeout($run);
    $event = C\lastx($timeouts->value);
    $retry = C\firstx($released->value);
    invariant(
        $event->job['id'] === $normal &&
            $event->timeout === 1.0 &&
            $retry->job === $event->job &&
            $retry->backoff === 11,
        'Worker timeout and backoff apply to a job without explicit settings',
    );

    $override = await $queue->push('deadline.fixture', 'job backoff');
    await expect_worker_timeout($run);
    $overridden = C\lastx($released->value);
    invariant(
        $overridden->job['id'] === $override && $overridden->backoff === 17,
        'Per-job backoff overrides the worker fallback',
    );

    $disabled = await $queue->push('deadline.fixture', 'disabled');
    await $run();
    $success = C\lastx($attempts->value);
    invariant(
        $success->job['id'] === $disabled &&
            $success->successful() &&
            C\count($timeouts->value) === 3,
        'A job can disable the cooperative worker timeout',
    );
}

async function expect_worker_timeout(
    (function(): Awaitable<void>) $run,
): Awaitable<void> {
    try {
        await $run();
    } catch (TimeoutExceededException $_) {
        return;
    }
    invariant_violation('Expected an observed job timeout');
}

async function overlapping_worker_timeouts(
    Connection $db,
    string $lane,
): Awaitable<void> {
    $limited = new JobQueue($db, null, null, null, $lane.'-limited');
    $unlimited = new JobQueue($db, null, null, null, $lane.'-unlimited');
    $worker = new Worker(
        () ==> false,
        async ($_connection, $_lane) ==> false,
        async ($_connection, $_lane) ==> null,
    );
    $limitedOptions = new WorkerOptions('default', vec[], 128, null, 0, null);
    $limitedOptions->timeout = 1;
    $limitedOptions->maxTries = 1;
    $unlimitedOptions = new WorkerOptions('default', vec[], 128, null, 0, null);
    $unlimitedOptions->timeout = 0;
    foreach (vec[$limited, $unlimited] as $queue) {
        $queue->manage(
            'deadline.overlap',
            async ($attempt, $_) ==> await $attempt->pause(1400),
            $_ ==> shape(),
        );
        await $queue->push('deadline.overlap', '');
    }
    try {
        await Vec\from_async(vec[
            expect_worker_timeout(
                () ==> $worker->runNextJob(
                    'database',
                    dict['limited' => () ==> $limited->workOne()],
                    $limitedOptions,
                ),
            ),
            $worker->runNextJob(
                'database',
                dict['unlimited' => () ==> $unlimited->workOne()],
                $unlimitedOptions,
            ),
        ]);
        $failed = await $limited->failedJobs()->count();
        $otherFailed = await $unlimited->failedJobs()->count();
        invariant(
            $failed === 1 && $otherFailed === 0,
            'A worker deadline stays local to its asynchronous deliveries',
        );
    } finally {
        await $limited->forgetFailed(null, \time());
        await $unlimited->forgetFailed(null, \time());
    }
}

async function artisan_worker_defaults(
    Connection $db,
    string $lane,
): Awaitable<void> {
    $events = new WorkerEvents();
    $options = new Ref<vec<WorkerOptions>>(vec[]);
    $events->dispatcher->listen(async $event ==> {
        if ($event is WorkerStarting) $options->value[] = $event->workerOptions;
    });
    $console = \App\commands($db, null, false, $events);
    $queue = new JobQueue($db, null, null, null, $lane);
    $queue->register('announce', async $_ ==> {});
    try {
        $id = await $queue->push('announce', 'worker defaults');
        await $db->execute(
            Sql::raw('UPDATE lara_jobs SET attempts = 1 WHERE id = ')
                ->then(Sql::value($id)),
        );
        $base = vec['queue:work', '--connection=database', '--queue='.$lane];
        try {
            await \Hacklar\Test\Support\artisan(
                $console,
                Vec\concat($base, vec['--once', '--tries=1']),
            )->run();
            invariant_violation('Expected the Artisan attempt limit to apply');
        } catch (MaxAttemptsExceededException $_) {
        }
        $entry = await $queue->failedJobs()->find($id);
        invariant(
            $entry?->attempts === 2,
            'Artisan applied the worker retry budget to the stored delivery',
        );
        invariant(await $queue->retry($id), 'Retry the same stored delivery');
        await $db->execute(
            Sql::raw('UPDATE lara_jobs SET attempts = 4 WHERE id = ')
                ->then(Sql::value($id)),
        );
        await \Hacklar\Test\Support\artisan(
            $console,
            Vec\concat($base, vec[
                '--stop-when-empty',
                '--tries=0',
                '--timeout=0',
                '--backoff=2,5',
            ]),
        )->assertSuccessful()->run();
        $snapshot = C\lastx($options->value);
        $status = await $queue->status();
        invariant(
            $snapshot->timeout === 0 &&
                $snapshot->maxTries === 0 &&
                $snapshot->backoff === vec[2, 5] &&
                $status['ready'] === 0 &&
                $status['failed'] === 0,
            'Artisan parses timeout, retry and backoff settings and allows unlimited tries',
        );
        await \Hacklar\Test\Support\artisan(
            $console,
            Vec\concat($base, vec['--backoff=2,-1']),
        )
            ->assertExitCode(2)
            ->expectsOutputToContain('Invalid --backoff value')
            ->run();
    } finally {
        await $queue->clear();
        await $queue->forgetFailed(null, \time());
    }
}
