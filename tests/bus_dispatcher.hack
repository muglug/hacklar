namespace Hacklar\Test;

use type HH\Lib\Ref;
use type Illuminate\Bus\Dispatcher;
use type Illuminate\Contracts\Bus\{
    Dispatcher as DispatcherContract,
    QueueingDispatcher,
};
use type Illuminate\Database\Connection;
use type Illuminate\Support\Testing\Fakes\QueueFake;
use type Hacklar\{
    Executor,
    JobAttempt,
    JobPayload,
    JobQueue,
    QueueConnections,
    QueuedCommand,
    TypedJob,
    TypedJobHandler,
};

<<__EntryPoint>>
async function bus_dispatcher_test(): Awaitable<void> {
    await direct_bus_contract();

    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        await application_bus_contract($db);
    } finally {
        await $db->close();
    }
    echo "Bus dispatcher OK\n";
}

async function direct_bus_contract(): Awaitable<void> {
    $bus = new Dispatcher();
    $direct = await $bus->dispatchNow(async () ==> 12);
    $sync = await $bus->dispatchSync(async () ==> 34);
    $selected = await $bus->dispatch(async () ==> 'value');
    invariant(
        $direct === 12 &&
            $sync === 34 &&
            $selected === shape('result' => 'value'),
        'Direct bus execution retains the handler result',
    );

    try {
        $id = await $bus->dispatchToQueue(new QueuedCommand(shape(
            'name' => 'test',
            'payload' => 'wire contents',
        )));
        invariant_violation('A bus without a resolver dispatched %s', $id);
    } catch (\RuntimeException $failure) {
        invariant(
            $failure->getMessage() ===
                'A queue resolver is required to dispatch a queued command.',
            'Explicit queueing requires a resolver',
        );
    }
}

async function application_bus_contract(Connection $db): Awaitable<void> {
    $app = \App\application($db);
    $bus = $app->service<DispatcherContract>();
    $queueing = $app->service<QueueingDispatcher>();
    invariant(
        $app->service<Dispatcher>() === $bus && $bus === $queueing,
        'Both bus contracts resolve the shared application dispatcher',
    );

    $queue = $app->service<JobQueue>();
    $delivered = new Ref<vec<(string, string, bool)>>(vec[]);
    $job = new TypedJob('bus.typed', new JobPayload<string>(
        $value ==> $value,
        async (Executor $_db, mixed $wire) ==> $wire as string,
    ));
    $queue->manageTyped(
        $job,
        async ($attempt, $message) ==> {
            $delivered->value[] = tuple(
                $attempt->connection,
                $message,
                $attempt->transaction is nonnull,
            );
        },
        null,
        null,
        vec[
            (
                JobAttempt $attempt,
                string $message,
                TypedJobHandler<string> $next,
            ) ==> $next($attempt, 'wrapped '.$message),
        ],
    );

    await $db->transaction(async $transaction ==> {
        await $bus->dispatchSync($job->command('inline'), $transaction);
    });
    $queued = await $bus->dispatch($job->command('queued'));
    $queueId = $queued['job_id'] ?? null;
    invariant(
        $queueId is string &&
            $delivered->value === vec[tuple('sync', 'wrapped inline', true)],
        'A queueable bus command persists without running its handler immediately',
    );

    invariant(
        await $queue->workOne(),
        'The existing worker consumes the bus job',
    );
    invariant(
        $delivered->value ===
            vec[
                tuple('sync', 'wrapped inline', true),
                tuple('database', 'wrapped queued', false),
            ],
        'Both paths use the existing payload codec, middleware and attempt metadata',
    );

    $fake = new QueueFake($queue);
    $captured = await $queueing->dispatchToQueue(
        $job->command('capture', null, null, 12),
    );
    await $bus->dispatchSync($job->command('sync capture'));
    $fake->assertPushed('bus.typed', 2);
    $messages = $fake->jobs('bus.typed');
    invariant(
        $messages[0]['id'] === $captured &&
            $messages[0]['payload'] === '"capture"' &&
            $messages[0]['delay'] === 12 &&
            $messages[1]['connection'] === 'sync' &&
            \HH\Lib\C\count($delivered->value) === 2,
        'Both paths preserve queue fake interception and the wire payload',
    );

    $registry = $app->service<QueueConnections>();
    $priority = $registry->open($db, 'database', 'bus-priority');
    $id = await $queueing->dispatchToQueue(new QueuedCommand(
        shape('name' => 'announce', 'payload' => 'priority', 'delay' => 60),
        'database',
        'bus-priority',
    ));
    $namedStatus = await $priority->status();
    $defaultStatus = await $queue->status();
    invariant(
        $id !== '' &&
            $namedStatus['delayed'] === 1 &&
            $defaultStatus['delayed'] === 0,
        'The application resolver sends to the selected connection and lane',
    );
}
