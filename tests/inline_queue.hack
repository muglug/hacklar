namespace Hacklar\Test;

use namespace Hacklar;

<<__EntryPoint>>
async function inline_queue_test(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await $db->execute(
            Hacklar\Sql::raw('CREATE TABLE effects (id TEXT PRIMARY KEY)'),
        );
        foreach (
            vec[
                Hacklar\ImmediateQueue::SYNC,
                Hacklar\ImmediateQueue::DISCARD,
            ] as $mode
        ) {
            $queue = new Hacklar\JobQueue($db, null, null, $mode);
            $queue->register('write', async $id ==> {
                await Hacklar\Writes::insert(
                    $db,
                    'effects',
                    vec[dict['id' => $id]],
                );
            });
            await $queue->push('write', 'immediate', 300);
            await $db->transaction(async $tx ==> {
                await $queue->enqueue($tx, 'write', 'committed', 0);
                $count = (
                    await $tx->execute(
                        Hacklar\Sql::raw('SELECT id FROM effects'),
                    )
                )['rows'];
                invariant(
                    \HH\Lib\C\count($count) ===
                        ($mode === Hacklar\ImmediateQueue::SYNC ? 1 : 2),
                    'Wait for commit',
                );
            });
            try {
                await $db->transaction(async $tx ==> {
                    await $queue->enqueue($tx, 'write', 'aborted', 0);
                    throw new \DomainException('abort');
                });
            } catch (\DomainException $_) {
            }
            invariant(!(await $queue->workOne()), 'No persisted jobs');
        }
        $rows = (
            await $db->execute(
                Hacklar\Sql::raw('SELECT id FROM effects ORDER BY id'),
            )
        )['rows'];
        invariant(
            $rows === vec[dict['id' => 'committed'], dict['id' => 'immediate']],
            'Only committed synchronous jobs run',
        );
        $events = new \Illuminate\Events\Dispatcher<string>();
        $queue =
            new Hacklar\JobQueue($db, null, null, Hacklar\ImmediateQueue::SYNC);
        $events->listenQueued(
            $queue,
            'example',
            $v ==> $v,
            $v ==> $v,
            async $id ==> {
                await Hacklar\Writes::insert(
                    $db,
                    'effects',
                    vec[dict['id' => $id]],
                );
            },
            2,
            shape('when' => $s ==> $s !== 'skip'),
        );
        await $events->dispatch('skip');
        await $db->transaction(async $tx ==> {
            $events->afterCommit($tx, 'after-commit');
            await $events->dispatch('queued', $tx);
        });
        try {
            await $db->transaction(async $tx ==> {
                $events->afterCommit($tx, 'cancelled-after-commit');
                await $events->dispatch('cancelled-queued', $tx);
                throw new \DomainException('abort');
            });
        } catch (\DomainException $_) {
        }
        $effects = (
            await $db->execute(
                Hacklar\Sql::raw('SELECT id FROM effects ORDER BY id'),
            )
        )['rows'];
        invariant(
            \HH\Lib\Vec\map($effects, $r ==> $r['id'] ?? null) ===
                vec['after-commit', 'committed', 'immediate', 'queued'],
            'Queued and after-commit listener effects',
        );
        $captured = new \Illuminate\Support\Testing\Fakes\EventFake<string>(
            $s ==> $s === 'fake',
        );
        $calls = new \HH\Lib\Ref<vec<string>>(vec[]);
        $captured->listenAtDispatch(async ($s, $tx) ==> {
            $calls->value[] = $s.($tx is null ? '-outside' : '-inside');
        });
        $captured->listenAfterCommit(async $s ==> {
            $calls->value[] = $s.'-commit';
        });
        $later = new \Illuminate\Support\Defer\DeferredCallbackCollection();
        await $db->transaction(async $tx ==> {
            await $captured->dispatch('live', $tx);
            invariant(
                $calls->value === vec['live-inside'],
                'Listener deferred until commit',
            );
            $captured->background($later, 'fake', $tx);
        });
        $captured->background($later, 'fake');
        await $later->run();
        invariant(
            $captured->recorded() === vec['fake', 'fake'] &&
                $calls->value === vec['live-inside', 'live-commit'],
            'Selected events faked and deferred dispatch preserves duplicates',
        );
        $ctx = (new \Illuminate\Http\Request('GET', '/'))->context;
        $ctx->set('tenant', 'team');
        $ctx->set('internal', 42, true);
        $count = new \HH\Lib\Ref(0);
        $read = async () ==> {
            $count->value++;
            return 5;
        };
        concurrent {
            $one = await $ctx->once<int>('reads', $read);
            $two = await $ctx->once<int>('reads', $read);
        }
        invariant(
            $one === 5 && $two === 5 && $count->value === 1,
            'Concurrent callers share one context value',
        );
        $queue->contextual('count', async ($incoming, $value) ==> {
            invariant(
                $value === "\x00\xff" &&
                    $incoming->fields() === dict['tenant' => 'team'] &&
                    $incoming->getHidden('internal') === 42,
                'Job restores context',
            );
        });
        $contextJob = await $queue->pushContext($ctx, 'count', "\x00\xff", 0);
        invariant(
            \HH\Lib\Str\length($contextJob) === 48,
            'Contextual dispatch returns job ID',
        );
        $ctx->forget('tenant');
        invariant($ctx->fields() === dict[], 'Remove context fields');
        $phases = new \HH\Lib\Ref<vec<string>>(vec[]);
        $attempts = new \HH\Lib\Ref(0);
        $queue->observe($event ==> {
            $phases->value[] = $event['phase'];
        });
        $queue->register(
            'gated',
            async $payload ==> {
                invariant(
                    $payload === 'payload',
                    'Middleware forwarded payload',
                );
            },
            vec[async ($v, $next) ==> {
                $attempts->value++;
                if ($v === 'payload' && $attempts->value === 1)
                    throw new Hacklar\ReleaseJob(0);
                await $next($v);
            }],
        );
        await $queue->push('gated', 'payload');
        invariant(
            $phases->value ===
                vec['started', 'released', 'started', 'completed'],
            'Middleware release and lifecycle',
        );
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        await fake_queue_contract($db);
        await fake_queue_chain_contract($db);
        await inline_chain_growth($db);
        await sync_job_continuation($db);
        $run = await \Laravel\Workflow\WorkflowRuns::create(
            $db,
            'run',
            'approval',
            'sample',
            false,
        );
        $debounced = new Hacklar\JobQueue($db);
        $seen = new \HH\Lib\Ref<vec<string>>(vec[]);
        $debounced->register('fanout', async $value ==> {
            $seen->value[] = $value;
        });
        try {
            await $db->transaction(async $tx ==> {
                $ids = await $debounced->enqueueMany($tx, vec[
                    shape('name' => 'fanout', 'payload' => 'abort-a'),
                    shape('name' => 'fanout', 'payload' => 'abort-b'),
                ]);
                invariant(
                    \HH\Lib\C\count(keyset($ids)) === 2,
                    'Batch assigns distinct IDs',
                );
                throw new \DomainException('abort batch');
            });
        } catch (\DomainException $_) {
        }
        invariant(
            !await $debounced->workOne(),
            'Batch dispatch rolls back with the transaction',
        );
        $debounced->register('search', async $payload ==> {
            $seen->value[] = $payload;
        });
        foreach (vec['old', 'new'] as $payload)
            await $db->transaction(
                $tx ==> $debounced->debounce(
                    $tx,
                    'search',
                    'record',
                    $payload,
                    1,
                    4,
                ),
                1,
                true,
            );
        await $db->execute(
            Hacklar\Sql::raw('UPDATE lara_jobs SET available=0'),
        );
        do {
            $ran = await $debounced->workOne();
        } while ($ran);
        invariant($seen->value === vec['new'], 'Latest dispatch wins');
        $workflow = new \Laravel\Workflow\Workflow($db, $run, true);
        await $workflow->attribute('phase', 'received');
        await $workflow->attribute('phase', 'running');
        $tagged = await \Laravel\Workflow\WorkflowRuns::recent(
            $db,
            10,
            dict['phase' => 'running'],
        );
        invariant(
            ($tagged[0]['id'] ?? '') === $run,
            'Run attributes update and filter',
        );
        $debounced->workflow('tagged', async ($_flow, $_payload) ==> {});
        $unique = await $debounced->startWorkflow(
            'tagged',
            'one',
            'key',
            dict['tenant' => 'one'],
        );
        $same = await $debounced->startOnce('tagged', 'key', 'two');
        invariant($unique === $same, 'Idempotent starts share a run');
        $tries = new \HH\Lib\Ref(0);
        $commits = new \HH\Lib\Ref(0);
        $action = async (
            Hacklar\Transaction $inner,
            \Laravel\Workflow\StepAttempt $attempt,
        ) ==> {
            $tries->value++;
            $inner->afterCommit(async () ==> {
                $commits->value++;
            });
            await Hacklar\Writes::insert(
                $inner,
                'effects',
                vec[dict['id' => 'retry-write']],
            );
            if ($attempt['attempt'] === 1)
                throw new \Laravel\Workflow\RetryAfter(0, 'busy');
            return $attempt['key'];
        };
        $completed =
            await $workflow->retryStep('remote', $action, 2, vec[1], 30000);
        invariant(
            (await $workflow->retryStep('remote', $action)) === $completed,
            'Replay cached success',
        );
        invariant(
            $tries->value === 2 && $commits->value === 1,
            'Rolled back failed writes and callbacks',
        );
        invariant(
            await $workflow->waitWithin('will-time-out', 0) is null,
            'Signal timeout',
        );
        await $workflow->signal('will-time-out', 'late');
        invariant(
            await $workflow->waitWithin('will-time-out', 5) is null,
            'Timeout replay keeps earlier outcome',
        );
        invariant(
            await $workflow->waitFor('will-time-out') === 'late',
            'Late signal still available',
        );
        await $workflow->signal('arrived', '');
        invariant(
            await $workflow->waitWithin('arrived', 0) === '',
            'An empty signal arrived before the timeout',
        );
        $active = new \HH\Lib\Ref(0);
        $peak = new \HH\Lib\Ref(0);
        $operation = async (string $key) ==> {
            $active->value++;
            $peak->value = \HH\Lib\Math\maxva($peak->value, $active->value);
            await \HH\Asio\usleep(30000);
            $active->value--;
            return $key;
        };
        $branches = dict[
            'a' => () ==> $workflow->externalStep('a', $operation),
            'b' => () ==> $workflow->externalStep('b', $operation),
        ];
        $outputs = await $workflow->parallel($branches, 2);
        invariant(
            $peak->value === 2 &&
                ($outputs['a'] ?? null) !== ($outputs['b'] ?? null),
            'External steps overlap with distinct idempotency keys',
        );
        $peak->value = 0;
        invariant(
            await $workflow->parallel($branches, 2) === $outputs &&
                $peak->value === 0,
            'Completed branches replay their checkpoints',
        );
        $timed = $workflow->inbox('timed');
        invariant(await $timed->nextWithin(0) is null, 'Inbox expired');
        await $timed->deliver('delayed', '');
        $replay = $workflow->inbox('timed');
        invariant(
            await $replay->nextWithin(30) is null,
            'Timeout survives replay after arrival',
        );
        invariant(
            await $replay->nextWithin(30) === '',
            'Next read consumes late empty message',
        );
        $inbox = $workflow->inbox('votes');
        await $inbox->deliver('a', 'yes');
        await $inbox->deliver('a', 'yes');
        await $inbox->deliver('b', 'no');
        invariant((await $inbox->next()) === 'yes', 'First vote');
        invariant((await $inbox->next()) === 'no', 'Second vote');
        try {
            await $inbox->next();
            invariant_violation('Expected inbox to suspend');
        } catch (\Laravel\Workflow\WorkflowSuspended $_) {
        }
        invariant(
            (await $workflow->inbox('votes')->next()) === 'yes',
            'Replay returns original order',
        );
    } finally {
        await $db->close();
    }
}

async function inline_chain_growth(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    foreach (\App\Migrations\m_052_job_batches($db->dialect()) as $sql)
        await $db->execute($sql);
    $queue =
        new Hacklar\JobQueue($db, null, null, Hacklar\ImmediateQueue::SYNC);
    $bus = bind_test_batches($db, $queue);
    $seen = new \HH\Lib\Ref<vec<string>>(vec[]);
    $command = (string $value) ==> test_command('inline.growth', $value);
    $load = async (\Illuminate\Queue\Jobs\Job $attempt, string $value) ==> {
        $seen->value[] = $value;
        if ($value !== 'load' && $value !== 'standalone') return;
        invariant(
            ($attempt->command()?->chained !== vec[]) === ($value === 'load'),
            'Inline job sees its chain before changing it',
        );
        $attempt->prependToChain($bus->batch(vec[$command('parallel')]));
        $attempt->appendToChain($command('new tail'));
    };
    $queue->manage('inline.growth', $load, $_ ==> shape());
    await $bus->chain(vec[$command('load'), $command('old tail')])->dispatch();
    invariant(
        $seen->value === vec['load', 'parallel', 'old tail', 'new tail'],
        'Inline chain changes run a prepended batch before the rest of the chain',
    );
    $seen->value = vec[];
    await $queue->push('inline.growth', 'standalone');
    invariant(
        $seen->value === vec['standalone', 'parallel', 'new tail'],
        'Standalone synchronous queue handler can start a chain',
    );
}

async function sync_job_continuation(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $queue = new Hacklar\JobQueue($db);
    $seen = new \HH\Lib\Ref<vec<string>>(vec[]);
    $queue->register('sync.tail', async $value ==> {
        $seen->value[] = $value;
    });
    $queue->manage(
        'sync.head',
        async ($attempt, $value) ==> {
            invariant(
                $attempt->transaction is nonnull,
                'Sync job receives caller transaction',
            );
            $attempt->appendToChain(test_command('sync.tail', $value));
        },
        $_ ==> shape(),
    );
    try {
        await $db->transaction(async $tx ==> {
            await $queue->dispatchSync('sync.head', 'aborted', $tx);
            throw new \DomainException('Abort synchronous continuation');
        });
    } catch (\DomainException $_) {
    }
    invariant(
        !await $queue->workOne(),
        'Rolling back the caller drops the continuation',
    );
    await $db->transaction(
        $tx ==> $queue->dispatchSync('sync.head', 'committed', $tx),
    );
    invariant(
        $seen->value === vec[],
        'Synchronous source can start a durable continuation',
    );
    invariant(
        await $queue->workOne() && $seen->value === vec['committed'],
        'The committed continuation reaches the worker',
    );
}

async function fake_queue_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $queue = new Hacklar\JobQueue($db, null, null, null, 'fake-test');
    $live = new \HH\Lib\Ref<vec<string>>(vec[]);
    $queue->register(
        'fake.notice',
        async $_ ==> {
            throw new \RuntimeException('Captured job executed');
        },
    );
    $queue->register('live.notice', async $message ==> {
        $live->value[] = $message;
    });
    $fake = new \Illuminate\Support\Testing\Fakes\QueueFake(
        $queue,
        keyset['fake.notice'],
    );
    $fake->assertNothingPushed();
    $binary = "\0\xffjob\npayload";
    $at = \time() + 60;
    $captured = await $queue->push('fake.notice', $binary, 60);
    $record = $fake->jobs('fake.notice')[0];
    invariant(
        $record['id'] === $captured &&
            $record['payload'] === $binary &&
            $record['queue'] === 'fake-test' &&
            $record['connection'] === 'database' &&
            $record['delay'] === 60 &&
            $record['available_at'] >= $at,
        'Fake preserves binary payload, requested delay, scheduled time, and route',
    );

    $ids = await $db->transaction(
        async $tx ==> {
            $ids = await $queue->enqueueMany($tx, vec[
                shape(
                    'name' => 'fake.notice',
                    'payload' => 'first captured',
                    'delay' => 17,
                ),
                shape('name' => 'live.notice', 'payload' => 'live batch'),
                shape(
                    'name' => 'fake.notice',
                    'payload' => 'second captured',
                    'delay' => 43,
                ),
            ]);
            $fake->assertPushed('fake.notice');
            await \HH\Asio\usleep(1100000);
            return $ids;
        },
        1,
        true,
    );
    $captured_batch = $fake->jobs();
    invariant(
        $captured_batch[1]['id'] === $ids[0] &&
            $captured_batch[1]['payload'] === 'first captured' &&
            $captured_batch[1]['delay'] === 17 &&
            $captured_batch[2]['id'] === $ids[2] &&
            $captured_batch[2]['payload'] === 'second captured' &&
            $captured_batch[2]['delay'] === 43,
        'Bulk fake capture preserves dispatch order, IDs, and delays after commit',
    );

    try {
        await $db->transaction(
            async $tx ==> {
                await $queue->enqueue(
                    $tx,
                    'fake.notice',
                    'rolled back fake',
                    0,
                );
                await $queue->enqueue(
                    $tx,
                    'live.notice',
                    'rolled back live',
                    0,
                );
                throw new \DomainException('Rollback dispatch');
            },
            1,
            true,
        );
    } catch (\DomainException $_) {
    }
    $fake->assertPushed('fake.notice', 3);
    invariant(await $queue->workOne(), 'Unfaked job reaches the live queue');
    invariant(
        !await $queue->workOne() && $live->value === vec['live batch'],
        'Worker sees only the committed unfaked job',
    );

    $sync = new Hacklar\JobQueue($db, null, null, Hacklar\ImmediateQueue::SYNC);
    $sync->register(
        'fake.notice',
        async $_ ==> {
            throw new \RuntimeException('Sync capture executed');
        },
    );
    $sync->register('live.notice', async $message ==> {
        $live->value[] = $message;
    });
    $except = new \Illuminate\Support\Testing\Fakes\QueueFake(
        $sync,
        null,
        keyset['live.notice'],
    );
    await $sync->pushMany(vec[
        shape('name' => 'fake.notice', 'payload' => 'captured before sync run'),
        shape('name' => 'live.notice', 'payload' => 'live sync'),
    ]);
    $except->assertPushed('fake.notice');
    $except->assertPushed('live.notice', 0);
    $immediate = $except->jobs('fake.notice')[0];
    invariant($immediate['delay'] === 0, 'Immediate bulk job has zero delay');
    $debounced =
        await $sync->debounce(null, 'fake.notice', 'slot', 'debounced', 23);
    $record = $except->jobs('fake.notice')[1];
    invariant(
        $record['id'] === $debounced &&
            $record['delay'] === 23 &&
            $record['available_at'] <= \time(),
        'Sync debounce captures the requested interval and immediate availability',
    );
    invariant(
        $live->value === vec['live batch', 'live sync'],
        'Except keeps selected handlers live in sync mode',
    );
}

async function fake_queue_chain_contract(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    foreach (\App\Migrations\m_052_job_batches($db->dialect()) as $sql)
        await $db->execute($sql);
    $queue =
        new Hacklar\JobQueue($db, null, null, Hacklar\ImmediateQueue::SYNC);
    $bus = bind_test_batches($db, $queue);
    $calls = new \HH\Lib\Ref<vec<string>>(vec[]);
    $handle = async (string $body) ==> {
        $calls->value[] = $body;
    };
    $queue->register('captured', $handle);
    $queue->register('live', $handle);
    $fake = new \Illuminate\Support\Testing\Fakes\QueueFake(
        $queue,
        keyset['captured'],
    );
    $head = test_command('captured', "head\0");
    $tail = test_command('live', "tail\xff");
    await $bus->chain(vec[$head, $tail])->dispatch();
    $fake->assertChained('captured', vec['live']);
    $fake->assertPushedWithChain('captured', vec['live']);
    $fake->assertPushedOnce('captured');
    $record = $fake->jobs('captured')[0];
    invariant(
        $record['payload'] === "head\0" &&
            $record['delay'] === 0 &&
            ($record['chain'] ?? null) ===
                vec[shape('name' => 'live', 'payload' => "tail\xff")] &&
            $calls->value === vec[],
        'Chain fake retains the ordered tail and runs no handlers',
    );

    await $bus->chain(vec[
        test_command('live', 'live head'),
        test_command('captured', 'live tail'),
    ])
        ->dispatch();
    $fake->assertPushed('captured', 2);
    invariant(
        $calls->value === vec['live head'] &&
            ($fake->jobs('captured')[1]['chain'] ?? vec[]) === vec[] &&
            $fake->jobs('captured')[1]['payload'] === 'live tail',
        'A chain with a live head runs it and captures the chained tail',
    );

    $batch = await $bus->batch(vec[
        test_command('captured', 'batched'),
        test_command('live', 'batched sibling'),
    ])
        ->dispatch();
    $captured = $fake->jobs('captured')[2];
    $fresh = (await $batch->fresh()) as nonnull;
    invariant(
        ($captured['batch_id'] ?? null) === $batch->id &&
            $captured['payload'] === 'batched' &&
            $calls->value === vec['live head', 'batched sibling'] &&
            $fresh->totalJobs === 2 &&
            $fresh->pendingJobs === 1,
        'A captured batch job carries its batch ID while its sibling runs',
    );
}
