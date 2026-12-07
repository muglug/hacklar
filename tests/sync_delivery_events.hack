namespace Hacklar\Test;

use namespace HH\Lib\{Str, Vec};
use type HH\Lib\Ref;
use type Illuminate\Contracts\Bus\Dispatcher;
use type Illuminate\Contracts\Http\Kernel;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Queue\Events\{
    JobAttempted,
    JobExceptionOccurred,
    JobFailed,
    JobProcessing,
};
use type Illuminate\Queue\WorkerEvent;
use type Illuminate\Support\Testing\Fakes\QueueFake;
use type Hacklar\Testing\ConsoleCommand;
use type Hacklar\{
    ImmediateQueue,
    JobQueue,
    QueuedCommand,
    ReleaseJob,
    WorkerEvents,
};

<<__EntryPoint>>
async function test_sync_delivery_events(): Awaitable<void> {
    $db = await \App\connect(null, ':memory:');
    try {
        await Migrator::run($db, \App\migrations($db->dialect()));
        await application_sync_delivery_contract($db);
        await committed_sync_delivery_contract($db);
        await artisan_sync_delivery_contract($db);
    } finally {
        await $db->close();
    }
    echo "Synchronous queue delivery events OK\n";
}

async function application_sync_delivery_contract(
    Connection $db,
): Awaitable<void> {
    $app = \App\application($db);
    $bus = $app->service<Dispatcher>();
    $jobs = $app->service<JobQueue>();
    $events = $app->service<WorkerEvents>()->dispatcher;
    $trace = new Ref<vec<string>>(vec[]);
    $observed = new Ref<vec<WorkerEvent>>(vec[]);
    $failure = new \RuntimeException('job failed');
    $events->listen(async $event ==> {
        if ($event is JobProcessing)
            throw new \RuntimeException('sync observer failed');
    });
    $events->listen(async $event ==> {
        $observed->value[] = $event;
        $trace->value[] =
            Str\strip_prefix(\get_class($event), 'Illuminate\\Queue\\Events\\');
    });
    $jobs->manage(
        'sync.delivery',
        async ($_attempt, $payload) ==> {
            $trace->value[] = 'run '.$payload;
            if ($payload === 'broken') throw $failure;
        },
        $_ ==> shape(),
        async ($_attempt, $payload, $_failure) ==> {
            $trace->value[] = 'fail '.$payload;
        },
    );

    await $bus->dispatchSync(async () ==> 1);
    invariant(
        $trace->value === vec[],
        'Direct bus callables have no queue delivery',
    );
    await $bus->dispatchSync(new QueuedCommand(shape(
        'name' => 'sync.delivery',
        'payload' => 'ok',
    )));
    $attempt = $observed->value[2] as JobAttempted;
    invariant(
        $trace->value ===
            vec['JobProcessing', 'run ok', 'JobProcessed', 'JobAttempted'] &&
            $attempt->connectionName === 'sync' &&
            $attempt->job['name'] === 'sync.delivery' &&
            $attempt->duration is nonnull &&
            $attempt->memoryUsage is null &&
            $attempt->successful(),
        'A synchronous job reports execution and duration without a worker memory sample',
    );

    $trace->value = vec[];
    $observed->value = vec[];
    $caught = null;
    try {
        await $bus->dispatchSync(new QueuedCommand(shape(
            'name' => 'sync.delivery',
            'payload' => 'broken',
        )));
    } catch (\RuntimeException $error) {
        $caught = $error;
    }
    invariant(
        $caught === $failure &&
            $trace->value ===
                vec[
                    'JobProcessing',
                    'run broken',
                    'JobExceptionOccurred',
                    'fail broken',
                    'JobFailed',
                    'JobAttempted',
                ] &&
            ($observed->value[1] as JobExceptionOccurred)->exception ===
                $failure &&
            ($observed->value[2] as JobFailed)->exception === $failure &&
            !($observed->value[3] as JobAttempted)->successful(),
        'A synchronous failure is reported before the failed hook and rethrows the original exception',
    );

    $trace->value = vec[];
    $observed->value = vec[];
    $app->withRouting(($router, $_services) ==> {
        $router->get('/sync-delivery', async $_ ==> {
            await $bus->dispatchAfterResponse(new QueuedCommand(shape(
                'name' => 'sync.delivery',
                'payload' => 'deferred',
            )));
            return new Response('ok', 200);
        });
    });
    $request = new Request('GET', '/sync-delivery');
    $kernel = $app->service<Kernel>();
    $response = await $kernel->handle($request);
    invariant(
        $trace->value === vec[],
        'Deferring a job does not report an early attempt',
    );
    await $kernel->terminate($request, $response);
    invariant(
        $trace->value ===
            vec[
                'JobProcessing',
                'run deferred',
                'JobProcessed',
                'JobAttempted',
            ],
        'After-response dispatch uses the same synchronous attempt lifecycle',
    );

    $trace->value = vec[];
    $observed->value = vec[];
    $fake = new QueueFake($jobs);
    await $bus->dispatchSync(new QueuedCommand(shape(
        'name' => 'sync.delivery',
        'payload' => 'faked',
    )));
    $fake->assertPushed('sync.delivery');
    invariant(
        $trace->value === vec[],
        'Intercepted jobs emit no execution events',
    );
}

async function committed_sync_delivery_contract(
    Connection $db,
): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $jobs =
        (new JobQueue($db, null, null, ImmediateQueue::SYNC, 'inline-events'))
            ->withDeliveryEvents($events);
    $trace = new Ref<vec<JobAttempted>>(vec[]);
    $seen = new Ref<vec<string>>(vec[]);
    $events->listen(async $event ==> {
        if ($event is JobAttempted) $trace->value[] = $event;
    });
    $jobs->register('inline.delivery', async $payload ==> {
        $seen->value[] = $payload;
        if ($payload === 'release' && $seen->value === vec['release'])
            throw new ReleaseJob(0);
    });
    $id = await $db->transaction(async $tx ==> {
        try {
            await $tx->savepoint(async $inner ==> {
                await $jobs->enqueue($inner, 'inline.delivery', 'discarded', 0);
                throw new \DomainException('rollback this savepoint');
            });
        } catch (\DomainException $_) {
        }
        $queued = await $jobs->enqueue($tx, 'inline.delivery', 'release', 0);
        invariant(
            $trace->value === vec[] && $seen->value === vec[],
            'Jobs and events wait for commit',
        );
        return $queued;
    });
    invariant(
        $seen->value === vec['release', 'release'] &&
            Vec\map(
                $trace->value,
                $event ==> tuple($event->job['id'], $event->job['attempts']),
            ) ===
                vec[tuple($id, 1), tuple($id, 2)] &&
            $trace->value[1]->successful(),
        'A savepoint rollback emits nothing and a committed inline retry keeps its identity',
    );
}

async function artisan_sync_delivery_contract(Connection $db): Awaitable<void> {
    $events = new WorkerEvents();
    $observed = new Ref<vec<JobAttempted>>(vec[]);
    $events->dispatcher->listen(async $event ==> {
        if ($event is JobAttempted) $observed->value[] = $event;
    });
    $result = await ConsoleCommand::run(
        \App\commands($db, null, false, $events),
        vec[
            'announce',
            'testing sync events',
            '--connection=sync',
            '--queue=cli-sync',
        ],
    );
    $result->assertSuccessful();
    $job = $observed->value[0]->job;
    invariant(
        $job['name'] === 'announce' &&
            $job['queue'] === 'cli-sync' &&
            Str\contains($result->output, $job['id']),
        'An ordinary Artisan command reports the selected sync queue and delivery id',
    );
}
