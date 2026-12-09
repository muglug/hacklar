namespace Hacklar\Test;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Illuminate\Bus\Dispatcher;
use type Illuminate\Contracts\Bus\{
    Dispatcher as DispatcherContract,
    QueueingDispatcher,
};
use type Illuminate\Contracts\Http\Kernel;
use type Illuminate\Database\Connection;
use type Illuminate\Http\{Request, Response};
use type Illuminate\Support\Testing\Fakes\QueueFake;
use type Hacklar\{JobQueue, QueueConnections, QueuedCommand, TypedJobHandler};
use type Laravel\Workflow\MemoryWorkflowDriver;

// A typed bus job: its generated codec stores the message as typed JSON.
final class BusTypedMessage
    implements
        \Illuminate\Contracts\Queue\ShouldQueue,
        \HackCompat\Queue\Codable {
    use \Illuminate\Bus\Queueable;
    use \TestJobCodecs\Hacklar\Test\BusTypedMessageCodec;

    const string JOB = 'bus.typed';

    public function __construct(public string $message) {}
}

<<__EntryPoint>>
async function bus_dispatcher_test(): Awaitable<void> {
    await direct_bus_contract();

    $db =
        await \Illuminate\Database\Connectors\SQLiteConnector::open(':memory:');
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        await application_bus_contract($db);
        await bulk_bus_dispatch($db);
        await bulk_bus_dispatch_with_workflows($db);
        await queue_routed_bus_dispatch($db);
        await after_response_bus_dispatch($db);
    } finally {
        await $db->close();
    }
    await console_bus_dispatch();
    echo "Bus dispatcher OK\n";
}

async function bulk_bus_dispatch(Connection $db): Awaitable<void> {
    $registry = new QueueConnections();
    $registry->add('batch-alternate', ($_db, $_lane, $_short) ==> null);
    $primary = $registry->open($db, 'database', 'bus-bulk');
    $primary->register('bus.bulk', async $_ ==> {});
    $fake = new QueueFake($primary);
    $second = $registry->open($db, 'batch-alternate', 'bus-bulk');
    $second->register('bus.bulk', async $_ ==> {});
    $trace = new Ref<vec<string>>(vec[]);
    $bus = new Dispatcher(($connection, $queue) ==> {
        invariant($queue === 'bus-bulk', 'Selected bulk lane is retained');
        $trace->value[] = (string)$connection;
        return $connection === 'database' ? $primary : $second;
    });
    $first = new QueuedCommand(
        shape('name' => 'bus.bulk', 'payload' => 'first'),
        'database',
        'bus-bulk',
    );
    $other = new QueuedCommand(
        shape('name' => 'bus.bulk', 'payload' => 'other', 'delay' => 600),
        'batch-alternate',
        'bus-bulk',
    );
    $secondOnPrimary = new QueuedCommand(
        shape('name' => 'bus.bulk', 'payload' => 'second', 'delay' => 30),
        'database',
        'bus-bulk',
    );
    await $bus->bulk(vec[
        $first,
        async () ==> {
            $trace->value[] = 'direct';
        },
        $other,
        $secondOnPrimary,
        async () ==> {
            $trace->value[] = 'last direct';
        },
    ]);
    $secondStatus = await $second->status();
    invariant(
        $trace->value ===
            vec['direct', 'last direct', 'database', 'batch-alternate'] &&
            Vec\map(
                $fake->jobs(),
                $job ==> tuple($job['payload'], $job['delay']),
            ) ===
                vec[tuple('first', 0), tuple('second', 30)] &&
            $secondStatus['delayed'] === 1,
        'Bulk dispatch runs direct commands eagerly and delivers each route once',
    );
    $delayed = (\Hacklar\QueueDispatch $job, string $_queue, mixed $_data) ==>
        $job['delay'] > 0;
    $fake->assertPushedTimes('bus.bulk', 2);
    $fake->assertPushedOn('bus-bulk', 'bus.bulk', $delayed);
    $fake->assertNotPushed(
        'bus.bulk',
        ($job, $_queue, $_data) ==> $job['payload'] === 'other',
    );
    $fake->assertNotPushed('bus.missing');
    $fake->assertCount(2);
    $fake->assertPushedWithoutChain('bus.bulk');
    invariant(
        $fake->hasPushed('bus.bulk') &&
            !$fake->hasPushed('bus.missing') &&
            C\count($fake->pushed('bus.bulk', $delayed)) === 1 &&
            C\count($fake->pushedJobs()['bus.bulk'] ?? vec[]) === 2 &&
            $fake->size('bus-bulk') === 2 &&
            $fake->size() === 0,
        'Queue fake inspection helpers',
    );
}

async function bulk_bus_dispatch_with_workflows(
    Connection $db,
): Awaitable<void> {
    $driver = new MemoryWorkflowDriver();
    $queue = (new QueueConnections())->open($db, null, 'bus-bulk-flows')
        ->withWorkflowDriver($driver, 'bus-flows');
    $queue->workflowResult(
        'bus.workflow',
        async ($_flow, $payload) ==> $payload,
    );
    $queue->register('bus.normal', async $_ ==> {});
    $fake = new QueueFake($queue);
    $workflows = new \Laravel\Workflow\Testing\FakeWorkflows($queue);
    $bus = new Dispatcher(($_connection, $_queue) ==> $queue);
    await $bus->bulk(vec[
        new QueuedCommand(shape('name' => 'bus.normal', 'payload' => 'first')),
        new QueuedCommand(shape('name' => 'bus.workflow', 'payload' => 'flow')),
        new QueuedCommand(shape('name' => 'bus.normal', 'payload' => 'last')),
    ]);
    $workflows->assertStartedTimes('bus.workflow', 1);
    invariant(
        Vec\map($fake->jobs(), $job ==> $job['payload']) ===
            vec['first', 'last'],
        'One route can use a separate workflow driver and ordinary jobs',
    );
}

async function queue_routed_bus_dispatch(Connection $db): Awaitable<void> {
    $registry = new QueueConnections();
    $queue = $registry->open($db, 'database', 'routed');
    $queue->register('bus.routed', async $_ ==> {});
    $queue->register('bus.plain', async $_ ==> {});
    $routes = new \Illuminate\Queue\QueueRoutes();
    $routes->set('bus.routed', 'reports', 'secondary');
    $routes->forward('reports', 'reports-v2', 'secondary');
    $routes->forward('mail', 'mail-v2');
    $routes->forward('audit', null, 'archive');
    $seen = new Ref<vec<string>>(vec[]);
    $bus = new Dispatcher(
        ($connection, $lane) ==> {
            $seen->value[] = ($connection ?? '-').'/'.($lane ?? '-');
            return $queue;
        },
        $routes,
    );
    $routed =
        new QueuedCommand(shape('name' => 'bus.routed', 'payload' => 'a'));
    $explicit = new QueuedCommand(
        shape('name' => 'bus.routed', 'payload' => 'b'),
        'database',
        'custom',
    );
    $mail = new QueuedCommand(
        shape('name' => 'bus.plain', 'payload' => 'c'),
        null,
        'mail',
    );
    $audit = new QueuedCommand(
        shape('name' => 'bus.plain', 'payload' => 'd'),
        null,
        'audit',
    );
    await $bus->dispatchToQueue($routed);
    await $bus->dispatchToQueue($explicit);
    await $bus->dispatchToQueue($mail);
    await $bus->dispatchToQueue($audit);
    invariant(
        $seen->value ===
            vec[
                'secondary/reports-v2',
                'database/custom',
                '-/mail-v2',
                'archive/audit',
            ] &&
            $bus->resolveConnectionFromQueueRoute($routed) === 'secondary' &&
            $bus->resolveQueueFromQueueRoute($mail) is null &&
            $routes->getRoute($mail) is null &&
            $routes->all() ===
                dict['bus.routed' => tuple('secondary', 'reports')],
        'Queue routes supply default connections and queues',
    );
}

async function after_response_bus_dispatch(Connection $db): Awaitable<void> {
    $app = \App\application($db);
    $bus = $app->get<Dispatcher>();
    $contract = $app->get<DispatcherContract>();
    $queue = $app->get<JobQueue>();
    $trace = new Ref<vec<string>>(vec[]);
    $queue->register('bus.after-response', async $label ==> {
        $trace->value[] = $label;
    });
    $app->errors->reportUsing(($request, $failure) ==> {
        $trace->value[] = 'report '.$request->path.' '.$failure->getMessage();
    });
    $app->terminating(async () ==> {
        $trace->value[] = 'application termination';
        await $contract->dispatchAfterResponse(async () ==> {
            $trace->value[] = 'scheduled during termination';
        });
        $trace->value[] = 'application termination finished';
    });
    $app->withRouting(($router, $_services) ==> {
        $router->get('/bus-defer-a', async $request ==> {
            $request->deferred->push(async () ==> {
                $trace->value[] = 'deferred';
            });
            await $contract->dispatchAfterResponse(
                async () ==> {
                    throw new \RuntimeException('deferred failure');
                },
            );
            await $contract->dispatchAfterResponse(new QueuedCommand(shape(
                'name' => 'bus.after-response',
                'payload' => 'queued command ran inline',
            )));
            return new Response('first', 200);
        });
        $router->get('/bus-defer-b', async $_ ==> {
            await $bus->dispatchAfterResponse(async () ==> {
                $trace->value[] =
                    'direct command saw '.(\ob_get_contents() as string);
            });
            return new Response('second', 200);
        });
        $router->get('/bus-inline', async $_ ==> {
            await $bus->dispatchAfterResponse(async () ==> {
                $trace->value[] = 'disabled deferral';
                throw new \RuntimeException('inline failure');
            });
            return new Response('inline', 200);
        });
    });

    $kernel = $app->get<Kernel>();
    $first = new Request('GET', '/bus-defer-a');
    $firstResponse = await $kernel->handle($first);
    invariant($trace->value === vec[], 'Handling does not dispatch early');
    \ob_start();
    try {
        await $app->handleRequest(new Request('GET', '/bus-defer-b'));
    } finally {
        $body = \ob_get_clean();
    }
    invariant(
        $body === 'second' &&
            $trace->value ===
                vec[
                    'application termination',
                    'application termination finished',
                    'direct command saw second',
                    'scheduled during termination',
                ],
        'A different request sends its response and only executes its own callbacks',
    );

    await $kernel->terminate($first, $firstResponse);
    await $kernel->terminate($first, $firstResponse);
    invariant(
        $trace->value ===
            vec[
                'application termination',
                'application termination finished',
                'direct command saw second',
                'scheduled during termination',
                'deferred',
                'application termination',
                'application termination finished',
                'report /bus-defer-a deferred failure',
                'queued command ran inline',
                'scheduled during termination',
                'application termination',
                'application termination finished',
                'scheduled during termination',
            ],
        'Deferred dispatch runs once, reports failures, and keeps running later jobs',
    );

    $bus->withoutDispatchingAfterResponses();
    $response = await $kernel->handle(new Request('GET', '/bus-inline'));
    $bus->withDispatchingAfterResponses();
    invariant(
        $response->status === 200 &&
            Vec\slice($trace->value, -2) ===
                vec['disabled deferral', 'report /bus-inline inline failure'],
        'Disabling deferral runs synchronously and still reports dispatch failures',
    );
}

async function console_bus_dispatch(): Awaitable<void> {
    $bus = new Dispatcher();
    $console = new \Illuminate\Console\Application();
    $console->interactive('bus-defer', 0, 0, async ($_, $io) ==> {
        await $bus->dispatchAfterResponse(() ==> $io->line('after'));
        await $io->line('during');
    });
    $result = \Hacklar\Test\Support\artisan($console, vec['bus-defer'])
        ->assertSuccessful();
    await $result->run();
    invariant(
        \HH\Lib\Str\contains($result->output(), "during\nafter\n"),
        'Deferred bus work runs after the command output',
    );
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
    $bus = $app->get<DispatcherContract>();
    $queueing = $app->get<QueueingDispatcher>();
    invariant(
        $app->get<Dispatcher>() === $bus && $bus === $queueing,
        'Both bus contracts resolve the shared application dispatcher',
    );
    $manager = $app->get<\Illuminate\Queue\QueueManager>();
    $manager->route('bus.app-routed', 'reports', 'sync');
    $manager->forward('reports', 'reports-v2', null);
    $routedCommand =
        new QueuedCommand(shape('name' => 'bus.app-routed', 'payload' => 'x'));
    invariant(
        $app->get<Dispatcher>()
            ->resolveConnectionFromQueueRoute($routedCommand) ===
            'sync' &&
            $manager->queueRoutes()->forwardedQueue('reports') === 'reports-v2',
        'The application dispatcher reads the queue manager routes',
    );

    $queue = $app->get<JobQueue>();
    $delivered = new Ref<vec<(string, string, bool)>>(vec[]);
    $job = BusTypedMessage::jobCodec();
    $queue->manageTyped(
        $job,
        async ($attempt, $message) ==> {
            $delivered->value[] = tuple(
                $attempt->connection,
                $message->message,
                $attempt->transaction is nonnull,
            );
        },
        null,
        null,
        vec[
            (
                \Illuminate\Queue\Jobs\Job $attempt,
                BusTypedMessage $message,
                TypedJobHandler<BusTypedMessage> $next,
            ) ==> $next(
                $attempt,
                new BusTypedMessage('wrapped '.$message->message),
            ),
        ],
    );

    await $db->transaction(async $transaction ==> {
        await $bus->dispatchSync(
            (new BusTypedMessage('inline'))->toQueuedCommand(),
            $transaction,
        );
    });
    $queued = await $bus->dispatch(
        (new BusTypedMessage('queued'))->toQueuedCommand(),
    );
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
        $job->command(new BusTypedMessage('capture'), null, null, 12),
    );
    await $bus->dispatchSync(
        $job->command(new BusTypedMessage('sync capture')),
    );
    $fake->assertPushed('bus.typed', 2);
    $messages = $fake->jobs('bus.typed');
    invariant(
        $messages[0]['id'] === $captured &&
            $messages[0]['payload'] ===
                '{"commandName":"Hacklar\\\\Test\\\\BusTypedMessage","command":{"message":"capture"}}' &&
            $messages[0]['delay'] === 12 &&
            $messages[1]['connection'] === 'sync' &&
            \HH\Lib\C\count($delivered->value) === 2,
        'Both paths preserve queue fake interception and the wire payload',
    );

    $registry = $app->get<QueueConnections>();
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
