namespace Hacklar\Test;

use namespace HH\Lib\Vec;
use namespace Hacklar;

<<__EntryPoint>>
async function workflow_fakes_tests(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        await fake_workflow_http_and_transactions($db);
        await fake_workflow_driver_starts($db);
        echo
            "Workflow starts, capture isolation, and transaction rollback passed\n";
    } finally {
        await $db->close();
    }
}

async function fake_workflow_http_and_transactions(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $queue = new Hacklar\JobQueue($db, null, null, null, 'workflow-fakes');
    $queue->workflowResult('fake.notice', async ($_run, $_input) ==> {
        invariant_violation('A captured workflow executed');
    });
    $queue->workflowResult('live.notice', async ($_run, $input) ==> $input);
    $queue->workflowResult('other.notice', async ($_run, $input) ==> $input);
    $queue->register('plain.notice', async $_input ==> {
        invariant_violation('A captured job executed');
    });
    $app = \Illuminate\Foundation\Application::configure()
        ->withServices(
            $services ==> $services->instance<Hacklar\JobQueue>($queue),
        )
        ->withRouting(($router, $services) ==> {
            $router->addRoute(
                Hacklar\Method::POST,
                '/notify',
                async $request ==> {
                    $payload = ($request->json()['recipient'] ?? null)
                        as string;
                    $id = await $services->get<Hacklar\JobQueue>()
                        ->startWorkflow('fake.notice', $payload, null);
                    return new \Illuminate\Http\Response(202, $id);
                },
            );
        })
        ->create();
    $fake = new \Laravel\Workflow\Testing\FakeWorkflows(
        $app->service<Hacklar\JobQueue>(),
        keyset['fake.notice', 'live.notice'],
        keyset['live.notice'],
    );
    $jobs = new \Illuminate\Support\Testing\Fakes\QueueFake(
        $queue,
        keyset['plain.notice'],
    );
    $fake->assertNothingStarted();
    $response = await $app->handle(new \Illuminate\Http\Request(
        'POST',
        '/notify',
        '{"recipient":"new@example.test"}',
        dict['content-type' => 'application/json'],
    ));
    invariant(
        $response->status === 202,
        'Application starts through its queue service',
    );
    $fake->assertStarted(
        'fake.notice',
        $start ==> $start['payload'] === 'new@example.test' &&
            $start['id'] === $response->body,
    );

    $context = new \Illuminate\Log\Context\Repository();
    $context->set('request', 'original');
    $binary = "email\0\xff";
    $ids = await $db->transaction(
        async $tx ==> {
            try {
                await $tx->savepoint(async $inner ==> {
                    await $queue->startWorkflow(
                        'fake.notice',
                        'savepoint rollback',
                        null,
                        dict[],
                        false,
                        null,
                        vec[],
                        $inner,
                    );
                    throw new \DomainException('Rollback savepoint');
                });
            } catch (\DomainException $_) {
            }
            $id = await $queue->startWorkflow(
                'fake.notice',
                $binary,
                'persistent-note',
                dict['tenant' => 'acme'],
                true,
                $context,
                vec['note.receipt'],
                $tx,
            );
            $context->set('request', 'changed');
            $batch = await $queue->enqueueMany($tx, vec[
                shape(
                    'name' => 'fake.notice',
                    'payload' => 'batch workflow',
                    'delay' => 30,
                ),
                shape('name' => 'plain.notice', 'payload' => 'batch job'),
                shape(
                    'name' => 'live.notice',
                    'payload' => 'batch live workflow',
                ),
            ]);
            $fake->assertStartedTimes('fake.notice', 1);
            $jobs->assertNothingPushed();
            return Vec\concat(vec[$id], $batch);
        },
        1,
        true,
    );
    try {
        await $db->transaction(
            async $tx ==> {
                await $queue->enqueue($tx, 'fake.notice', 'outer rollback', 0);
                await $queue->startUnique(
                    'fake.notice',
                    'rollback-key',
                    'unique rollback',
                    dict[],
                    false,
                    null,
                    vec[],
                    $tx,
                );
                throw new \DomainException('Rollback transaction');
            },
            1,
            true,
        );
    } catch (\DomainException $_) {
    }
    $fake->assertStartedTimes('fake.notice', 3);
    $fake->assertNotStarted(
        'fake.notice',
        $start ==> $start['payload'] === 'outer rollback',
    );
    $jobs->assertPushed('plain.notice');
    $record = $fake->starts()[1];
    list($savedContext, $_input) = \Illuminate\Log\Context\Repository::decode(
        $record['context'] as nonnull,
    );
    invariant(
        $record['id'] === $ids[0] &&
            $record['payload'] === $binary &&
            $record['key'] === 'persistent-note' &&
            $record['unique'] is null &&
            $record['attributes'] === dict['tenant' => 'acme'] &&
            $record['purge'] &&
            $record['tokens'] === vec['note.receipt'] &&
            $savedContext->get('request') === 'original',
        'Capture preserves the committed start and encoded request snapshot',
    );
    invariant(
        $fake->starts()[2]['id'] === $ids[1],
        'Capture order follows batch commit',
    );
    invariant(
        $jobs->jobs()[0]['id'] === $ids[2],
        'Job fake remains independent',
    );

    $alternate = $queue->forGroupRoute('database', 'workflow-alt');
    $soonest = \time() + 50;
    $delayed = await $alternate->push('fake.notice', 'alternate route', 50);
    $fake->assertStarted(
        'fake.notice',
        $start ==> $start['id'] === $delayed &&
            $start['available_at'] >= $soonest &&
            $start['connection'] === 'database' &&
            $start['queue'] === 'workflow-alt',
    );
    $first =
        await $queue->startOnce('fake.notice', 'retained-key', 'first once');
    $second =
        await $queue->startOnce('fake.notice', 'retained-key', 'second once');
    invariant(
        $first !== $second,
        'Captured starts have no stored-key reservation',
    );
    $unique =
        await $queue->startUnique('fake.notice', 'active-key', 'first unique');
    $repeated =
        await $queue->startUnique('fake.notice', 'active-key', 'second unique');
    invariant(
        !$unique['existing'] &&
            !$repeated['existing'] &&
            $unique['id'] !== $repeated['id'],
        'Captured unique starts do not reserve active keys',
    );
    $fake->assertStarted(
        'fake.notice',
        $start ==>
            $start['id'] === $unique['id'] && $start['unique'] === 'active-key',
    );

    foreach (
        vec[
            () ==> $queue->startWorkflow(
                'fake.notice',
                'bad attribute',
                null,
                dict['Invalid' => 'value'],
            ),
            () ==> $queue->startWorkflow(
                'fake.notice',
                'bad token',
                null,
                dict[],
                false,
                null,
                vec[''],
            ),
            () ==> $queue->startWorkflow('unknown.workflow', 'bad name', null),
        ] as $start
    ) {
        $accepted = false;
        try {
            await $start();
            $accepted = true;
        } catch (\HH\InvariantException $_) {
        }
        invariant(!$accepted, 'Invalid workflow start must be rejected');
    }
    $fake->assertStartedTimes('fake.notice', 8);
    foreach ($fake->starts() as $start) {
        invariant(
            (await $queue->inspectWorkflow($start['id'])) is null,
            'Captured ID is absent from the run store',
        );
    }
    invariant(
        (await $queue->workflowTokenOwner('note.receipt')) is null,
        'Fake did not reserve tokens',
    );

    $live = await $queue->startUnique('live.notice', 'live-key', 'live');
    $duplicate =
        await $queue->startUnique('live.notice', 'live-key', 'different');
    invariant(
        !$live['existing'] &&
            $duplicate['existing'] &&
            $duplicate['id'] === $live['id'],
        'Excluded SQL workflow preserves unique reservation',
    );
    $other = await $queue->startWorkflow(
        'other.notice',
        'outside only filter',
        null,
    );
    $fake->assertNotStarted('live.notice');
    $fake->assertNotStarted('other.notice');
    for ($count = 0; $count < 3; $count++) {
        invariant(
            await $queue->workOne(),
            'Unfaked workflow reaches the worker',
        );
    }
    foreach (vec[$ids[3], $live['id'], $other] as $id) {
        $run = await $queue->inspectWorkflow($id);
        invariant(
            ($run['state'] ?? null) === 'completed',
            'Unfaked workflow completes',
        );
    }
    invariant(
        !await $queue->workOne(),
        'No captured workflow left a queue row',
    );
}

async function fake_workflow_driver_starts(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $clock = new Hacklar\Clock('UTC', 100);
    $driver = new \Laravel\Workflow\MemoryWorkflowDriver($clock);
    $queue = (new Hacklar\JobQueue($db, null, null, null, 'memory-fakes'))
        ->withWorkflowDriver($driver, 'memory-fakes');
    $queue->workflowResult('fake.memory', async ($_run, $_input) ==> {
        invariant_violation('A captured driver workflow executed');
    });
    $queue->workflowResult('live.memory', async ($_run, $input) ==> $input);
    $fake = new \Laravel\Workflow\Testing\FakeWorkflows(
        $queue,
        null,
        keyset['live.memory'],
    );
    $ids = await $queue->pushMany(vec[
        shape('name' => 'fake.memory', 'payload' => 'a', 'delay' => 7),
        shape('name' => 'fake.memory', 'payload' => 'b'),
    ]);
    invariant(
        $fake->starts()[0]['available_at'] === 107 &&
            $fake->starts()[1]['available_at'] === 100,
        'Driver capture uses its own clock',
    );
    $fake->assertStartedTimes('fake.memory', 2);
    foreach ($ids as $id) {
        invariant(
            (await $driver->find($id)) is null,
            'Captured driver run was never saved',
        );
    }
    $live = await $queue->startWorkflow('live.memory', 'driver live', null);
    invariant(
        await $queue->advanceWorkflow($live),
        'Excluded driver workflow runs normally',
    );
    $completed = await $driver->find($live);
    invariant(
        ($completed['output'] ?? null) === 'driver live',
        'Driver returned its actual output',
    );
    $fake->assertNotStarted('live.memory');

    $separate = new Hacklar\JobQueue($db, null, null, null, 'unfaked-queue');
    $separate->workflowResult('fake.memory', async ($_run, $input) ==> $input);
    $id = await $separate->startWorkflow('fake.memory', 'other queue', null);
    invariant(
        (await $separate->inspectWorkflow($id)) is nonnull,
        'Unattached queue remains live',
    );
    $fake->assertStartedTimes('fake.memory', 2);
}
