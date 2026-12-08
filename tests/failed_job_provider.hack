namespace Hacklar\Test;

use namespace HH\Lib\{SecureRandom, Vec};
use type HH\Lib\Ref;
use type Illuminate\Database\Connection;
use type Illuminate\Database\Migrations\Migrator;
use type Illuminate\Queue\{RedisQueue, SqsQueue};
use type Illuminate\Queue\Events\JobRetryRequested;
use type Illuminate\Queue\Failed\{
    CountableFailedJobProvider,
    FailedJobProviderInterface,
};
use type Hacklar\Testing\FakeHttpClient;
use type Hacklar\{FailedJob, JobEnqueueEvents, JobQueue, Sql, WorkerEvents};

<<__EntryPoint>>
async function failed_job_provider_tests(): Awaitable<void> {
    $lane = 'failed-'.SecureRandom\string(12, 'abcdef0123456789');
    $redis = \App\setting('TEST_FAILED_QUEUE_REDIS', '') === '1';
    $db = await \App\connect(null, ':memory:');
    try {
        await Migrator::run($db, \App\migrations($db->dialect()));
        $transport = $redis
            ? new RedisQueue(\App\redis('hacklar:test:'.$lane.':'), $lane)
            : null;
        $queue = new JobQueue($db, $transport, null, null, $lane);
        try {
            await failed_provider_contract(
                $queue,
                $redis ? 'redis' : 'database',
                $lane,
            );
        } finally {
            await $queue->clear();
            await $queue->forgetFailed(null, \time());
        }
        if (!$redis) {
            await failed_sqs_lookup($db);
            await failed_job_commands($db, $lane.'-cli');
        }
    } finally {
        await $db->close();
    }
    echo "Failed-job provider and commands OK\n";
}

async function failed_provider_contract(
    JobQueue $queue,
    string $connection,
    string $lane,
): Awaitable<void> {
    $events = (new WorkerEvents())->dispatcher;
    $queue->withDeliveryEvents($events);
    $queue->register(
        'failed.fixture',
        async $_ ==> {
            throw new \DomainException('provider test');
        },
        vec[],
        shape('tries' => 1),
    );
    $provider = $queue->failedJobs();
    $seen = new Ref<vec<JobRetryRequested>>(vec[]);
    $stillFailed = new Ref<bool>(false);
    $events->listen(async $event ==> {
        if ($event is JobRetryRequested) {
            $seen->value[] = $event;
            $stillFailed->value = (await $provider->find($event->job->id))
                is nonnull;
        }
    });
    $payload = $connection === 'redis' ? "\x00failed\xff" : "\x00failed";
    $id = await $queue->push('failed.fixture', $payload);
    await fail_provider_delivery($queue);
    $failedAt = await assert_failed_provider_storage(
        $provider,
        $provider,
        $id,
        $connection,
        $lane,
        $payload,
    );
    $exact = (new \DateTimeImmutable())->setTimestamp($failedAt);
    invariant(
        await $provider->prune($exact) === 0,
        'Pruning keeps the boundary timestamp',
    );
    invariant(
        await $provider->retry($id),
        'Retry changes the existing failed delivery',
    );
    $afterRetry = await $provider->find($id);
    $retryEvent = \HH\Lib\C\firstx($seen->value);
    invariant(
        $afterRetry is null &&
            $retryEvent->job->id === $id &&
            $retryEvent->payload() === $payload &&
            $stillFailed->value,
        'The retry request reports the failed snapshot before requeueing',
    );
    await fail_provider_delivery($queue);
    $repeated = await $provider->find($id);
    invariant($repeated?->attempts === 1, 'Retry reset the attempt budget');
    invariant(
        await $provider->forget($id),
        'Forget removes the original failed record',
    );
    invariant(
        !await $provider->forget($id),
        'Forgetting an absent record reports false',
    );
    await $queue->push('failed.fixture', 'recent');
    await fail_provider_delivery($queue);
    invariant(
        await $provider->flush(24) === 0,
        'Age-filtered flush keeps fresh failures',
    );
    invariant(
        await $provider->flush() === 1,
        'Unfiltered flush removes remaining failures',
    );
}

async function assert_failed_provider_storage(
    FailedJobProviderInterface $provider,
    CountableFailedJobProvider $counter,
    string $id,
    string $connection,
    string $lane,
    string $payload,
): Awaitable<int> {
    $entry = (await $provider->find($id)) as nonnull;
    $rows = await $provider->all();
    $ids = await $provider->ids($lane);
    $wrongLane = await $provider->ids('other');
    $count = await $counter->count($connection, $lane);
    $otherCount = await $counter->count('other');
    $missing = await $provider->find('');
    $failedAt = $entry->failedAt as nonnull;
    invariant(
        $entry->connection === $connection &&
            $entry->queue === $lane &&
            $entry->name === 'failed.fixture' &&
            $entry->payload === $payload &&
            $entry->attempts === 1 &&
            $failedAt > 0 &&
            $rows[0]->id === $id &&
            $ids === vec[$id] &&
            $wrongLane === vec[] &&
            $count === 1 &&
            $otherCount === 0 &&
            $missing is null,
        'The scoped provider reads original IDs, exact payload bytes, and retention markers',
    );
    return $failedAt;
}

async function fail_provider_delivery(JobQueue $queue): Awaitable<void> {
    try {
        await $queue->workOne();
    } catch (\DomainException $failure) {
        invariant(
            $failure->getMessage() === 'provider test',
            'Preserve the original job failure',
        );
        return;
    }
    invariant_violation('Expected a failed queue attempt');
}

async function failed_sqs_lookup(Connection $db): Awaitable<void> {
    $transport = new SqsQueue(
        $db,
        new FakeHttpClient($request ==> {
            invariant(
                ($request['headers']['X-Amz-Target'] ?? null) ===
                    'AmazonSQS.DeleteMessage',
                'Recording a failure acknowledges that delivery',
            );
            return shape('status' => 200, 'body' => '');
        }),
        'https://sqs.example',
        'https://sqs.example/failed-provider',
        60,
        'default',
        null,
    );
    $id = SecureRandom\string(48, 'abcdef0123456789');
    await $transport->reject(shape(
        'id' => $id,
        'name' => 'failed.sqs',
        'payload' => "\xffsqs",
        'token' => 'receipt',
        'attempts' => 5,
    ));
    $provider = (new JobQueue($db, $transport))->failedJobs();
    $job = (await $provider->find($id)) as nonnull;
    invariant(
        $job->connection === 'sqs' &&
            $job->name === 'failed.sqs' &&
            $job->payload === "\xffsqs" &&
            $job->attempts === 5 &&
            $job->failedAt is nonnull,
        'SQS failed rows decode the stored payload and retain the reported attempt count',
    );
    invariant(await $provider->count() === 1, 'SQS counts local failed jobs');
    invariant(
        await $provider->forget($id),
        'SQS forget removes the stored failed job',
    );
}

async function failed_job_commands(
    Connection $db,
    string $lane,
): Awaitable<void> {
    $queue = new JobQueue($db, null, null, null, $lane);
    $queue->register(
        'announce',
        async $_ ==> {
            throw new \DomainException('provider test');
        },
        vec[],
        shape('tries' => 1),
    );
    $events = new WorkerEvents();
    $retried = new Ref<vec<FailedJob>>(vec[]);
    $events->dispatcher->listen(async $event ==> {
        if ($event is JobRetryRequested) $retried->value[] = $event->job;
    });
    $console = \App\commands($db, null, false, $events);
    $run = (vec<string> $args) ==> \Hacklar\Test\Support\artisan(
        $console,
        Vec\concat($args, vec['--queue='.$lane]),
    );
    try {
        $first = await $queue->push('announce', 'first');
        await fail_provider_delivery($queue);
        $second = await $queue->push('announce', 'second');
        await fail_provider_delivery($queue);
        $listed = $run(vec['queue:failed', '--json'])->assertSuccessful();
        await $listed->run();
        $list = JobEnqueueEvents::decodePayload($listed->output()) as vec<_>;
        $row = $list[0] as dict<_, _>;
        invariant(
            ($row['class'] ?? null) === 'announce',
            'queue:failed --json lists the job name as its class',
        );
        await $run(vec['queue:retry', 'missing', $first, $first, $second])
            ->assertSuccessful()
            ->expectsOutputToContain(
                'Unable to find failed job with ID [missing].',
            )
            ->run();
        $ids = Vec\map($retried->value, $job ==> $job->id);
        invariant(
            $ids === vec[$first, $second],
            'Artisan retries multiple IDs in order without duplicates',
        );
        await fail_provider_delivery($queue);
        await fail_provider_delivery($queue);
        await $run(vec['queue:retry'])->assertSuccessful()->run();
        $remaining = await $queue->failedJobs()->count();
        invariant(
            $remaining === 0,
            'Queue-only retry selects all failed entries on that lane',
        );
        await fail_provider_delivery($queue);
        await fail_provider_delivery($queue);
        await $run(vec['queue:forget', $second])->assertSuccessful()->run();
        await $db->execute(
            Sql::raw('UPDATE lara_jobs SET failed_at = ')
                ->then(Sql::value(\time() - 36 * 3600))
                ->then(Sql::raw(' WHERE id = '))
                ->then(Sql::value($first)),
        );
        await $run(vec['queue:prune-failed'])
            ->assertSuccessful()
            ->expectsOutputToContain('1 entries deleted.')
            ->run();
        $remaining = await $queue->failedJobs()->ids();
        invariant($remaining === vec[], 'Prune defaults to 24 hours');
    } finally {
        await $queue->clear();
        await $queue->forgetFailed(null, \time());
    }
}
