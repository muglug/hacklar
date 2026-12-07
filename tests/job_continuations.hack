namespace Hacklar\Test;

use namespace HH\Lib\Str;
use namespace Hacklar;

async function standalone_job_continuations(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
): Awaitable<void> {
    await standalone_nested_continuation($queue);
    await retrying_standalone_continuation($queue);
    await deleted_standalone_continuation($queue);
    await invalid_standalone_continuation($db, $queue, false);
    await invalid_standalone_continuation($db, $queue, true);
    await broker_continuation_replay($db);
    $queue->effects = dict[];
    $queue->policy = dict[];
}

async function standalone_nested_continuation(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->effects['standalone source'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        invariant(
            $attempt->batchId() is null && $attempt->chainId() is null,
            'A standalone attempt begins outside a group',
        );
        $batch = new Hacklar\JobGroupPlan(
            Hacklar\JobGroupMode::BATCH,
            vec[inherited_growth_job('standalone batch member')],
            nested_entry('standalone inner callback', NESTED_CALLBACKS),
        );
        $attempt->appendToChain(
            vec[nested_job('standalone tail', NESTED_MEMBERS)],
        );
        $attempt->prependToChain(
            vec[nested_job('standalone prefix', NESTED_ORIGIN)],
        );
        $attempt->prependToChain(vec[shape('group' => $batch)]);
    };
    $source = await $queue->members->push('nested.record', 'standalone source');
    invariant(
        await $queue->members->workOne(),
        'Run the standalone source job',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The most recent prepend runs first',
    );
    invariant(
        await $queue->members->workOne(),
        'The nested batch inherits the source route',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The continuation waits for the nested callback',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'Run the nested group callback',
    );
    invariant(await $queue->origin->workOne(), 'Run the earlier prepend');
    invariant(await $queue->members->workOne(), 'Run the appended tail');
    invariant(
        !await $queue->members->workOne(),
        'The standalone delivery and tail have settled',
    );
    $original = $queue->calls[0][1];
    $member = $queue->calls[1][1];
    $prefix = $queue->calls[3][1];
    $tail = $queue->calls[4][1];
    $chain = $prefix->chainId();
    invariant(
        $original->id === $source &&
            $original->chainId() is null &&
            $chain is nonnull &&
            $chain === $tail->chainId() &&
            $member->batchId() is nonnull &&
            $member->connection === nested_member_connection() &&
            $member->queue === NESTED_MEMBERS &&
            $queue->names() ===
                vec[
                    'standalone source',
                    'standalone batch member',
                    'standalone inner callback',
                    'standalone prefix',
                    'standalone tail',
                ],
        'Standalone continuations introduce a chain while preserving route and callback order',
    );
    $progress = (await $queue->members->groups()->progress($chain)) as nonnull;
    invariant(
        $progress['finished'] && $progress['completed'] === 3,
        'The continuation group is durable and finished',
    );
}

async function retrying_standalone_continuation(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->policy['standalone retry'] =
        shape('tries' => 3, 'backoff' => vec[0]);
    $queue->effects['standalone retry'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        if ($attempt->number === 1) {
            $attempt->prependToChain(
                vec[nested_job('released continuation', NESTED_ORIGIN)],
            );
            throw new Hacklar\ReleaseJob(0);
        }
        if ($attempt->number === 2) {
            $attempt->appendToChain(
                vec[nested_job('failed continuation', NESTED_ORIGIN)],
            );
            throw new \DomainException('Retry standalone source');
        }
        $attempt->appendToChain(
            vec[nested_job('successful continuation', NESTED_ORIGIN)],
        );
    };
    $source = await $queue->members->push('nested.record', 'standalone retry');
    invariant(
        await $queue->members->workOne(),
        'Release the first source attempt',
    );
    invariant(
        !await $queue->origin->workOne(),
        'Release stages no continuation',
    );
    await expect_job_failure<\DomainException>($queue->members);
    invariant(
        !await $queue->origin->workOne(),
        'A failed attempt stages no continuation',
    );
    invariant(
        await $queue->members->workOne(),
        'The third source attempt succeeds',
    );
    invariant(
        await $queue->origin->workOne(),
        'Only the success schedules its continuation',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The discarded continuation requests stayed absent',
    );
    for ($index = 0; $index < 3; $index++) {
        $attempt = $queue->calls[$index][1];
        invariant(
            $attempt->id === $source &&
                $attempt->number === $index + 1 &&
                $attempt->chainId() is null,
            'Retries stay on the standalone delivery with a fresh attempt',
        );
    }
    invariant(
        $queue->names() ===
            vec[
                'standalone retry',
                'standalone retry',
                'standalone retry',
                'successful continuation',
            ],
        'Continuation effects are scoped to the successful source attempt',
    );
}

async function deleted_standalone_continuation(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->effects['standalone delete'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        $attempt->appendToChain(
            vec[nested_job('after explicit delete', NESTED_ORIGIN)],
        );
        throw new Hacklar\DeleteJob();
    };
    await $queue->members->push('nested.record', 'standalone delete');
    invariant(
        await $queue->members->workOne(),
        'Acknowledge the explicitly deleted source',
    );
    invariant(
        await $queue->origin->workOne(),
        'Explicit deletion schedules the planned continuation',
    );
    invariant(
        $queue->names() === vec['standalone delete', 'after explicit delete'] &&
            $queue->calls[1][1]->chainId() is nonnull,
        'The deleted job still creates an ordinary continuation chain',
    );
}

async function invalid_standalone_continuation(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
    bool $fromOrigin,
): Awaitable<void> {
    $queue->calls = vec[];
    $source = $fromOrigin ? $queue->origin : $queue->members;
    $target = $fromOrigin ? $queue->members : $queue->origin;
    $lane = $fromOrigin ? NESTED_MEMBERS : NESTED_ORIGIN;
    $queue->policy['invalid standalone'] =
        shape('tries' => 2, 'backoff' => vec[0]);
    $queue->effects['invalid standalone'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        if ($attempt->number === 1) {
            $invalid = new Hacklar\JobGroupPlan(
                Hacklar\JobGroupMode::BATCH,
                vec[
                    shape(
                        'job' => shape(
                            'name' => 'unregistered-standalone-child',
                            'payload' => '',
                        ),
                    ),
                ],
            );
            $attempt->appendToChain(vec[
                nested_job('partial continuation', $lane),
                shape('group' => $invalid),
            ]);
            return;
        }
        $attempt->appendToChain(
            vec[nested_job('validated continuation', $lane)],
        );
    };
    $count = Hacklar\Sql::raw(
        'SELECT (SELECT COUNT(*) FROM lara_job_groups) AS group_total, (SELECT COUNT(*) FROM lara_job_continuations) AS receipt_total',
    );
    $before = await $db->execute($count);
    $id = await $source->push('nested.record', 'invalid standalone');
    try {
        await $source->workOne();
        invariant_violation(
            'Expected continuation staging to reject the unregistered nested job',
        );
    } catch (\HH\InvariantException $failure) {
        invariant(
            Str\contains(
                $failure->getMessage(),
                'unregistered-standalone-child',
            ),
            'The unregistered child is what prevents staging',
        );
    }
    $after = await $db->execute($count);
    invariant(
        $before['rows'] === $after['rows'],
        'Failed staging leaves no group rows or broker receipt',
    );
    invariant(
        !await $target->workOne(),
        'No prefix from the invalid plan can run',
    );
    invariant(
        await $source->workOne(),
        'Failed staging can retry the original job',
    );
    invariant(await $target->workOne(), 'The corrected continuation runs');
    invariant(
        !await $target->workOne(),
        'Only the validated continuation was staged',
    );
    invariant(
        $queue->names() ===
            vec[
                'invalid standalone',
                'invalid standalone',
                'validated continuation',
            ] &&
            $queue->calls[1][1]->id === $id &&
            $queue->calls[1][1]->number === 2,
        'Staging failure follows the source attempt budget without publishing a partial chain',
    );
}

final class ContinuationAckLost extends \RuntimeException {}

final class ContinuationRedelivery extends Hacklar\QueueTransport {
    const string SOURCE = 'replay.source';
    private dict<string, Hacklar\QueueJob> $ready = dict[];
    private bool $missedAck = false;
    public int $sourceClaims = 0;

    public function outbox(): Hacklar\QueueOutbox {
        return new Hacklar\QueueOutbox(
            \Illuminate\Queue\RedisQueue::OUTBOX,
            null,
            'continuation-replay',
        );
    }

    public async function publish(
        string $id,
        string $name,
        string $payload,
        int $_at,
    ): Awaitable<void> {
        $this->ready[$id] = shape(
            'id' => $id,
            'name' => $name,
            'payload' => $payload,
            'token' => $id,
            'attempts' => 0,
        );
    }

    public async function claim(): Awaitable<?Hacklar\QueueJob> {
        $job = \HH\Lib\C\first($this->ready);
        if ($job is null) return null;
        $job['attempts'] = ($job['attempts'] ?? 0) + 1;
        if ($job['name'] === self::SOURCE) $this->sourceClaims++;
        $this->ready[$job['id']] = $job;
        return $job;
    }

    public async function finish(
        Hacklar\QueueJob $job,
        ?int $_resumeAt,
    ): Awaitable<void> {
        if ($job['name'] === self::SOURCE && !$this->missedAck) {
            $this->missedAck = true;
            throw new ContinuationAckLost();
        }
        unset($this->ready[$job['id']]);
    }

    public async function reject(
        Hacklar\QueueJob $_job,
        ?\Throwable $_failure = null,
    ): Awaitable<void> {
        throw new \RuntimeException(
            'Old source should be acknowledged even after attempt exhaustion',
        );
    }

    public async function status(): Awaitable<Hacklar\QueueStatus> {
        return shape(
            'ready' => \HH\Lib\C\count($this->ready),
            'delayed' => 0,
            'reserved' => 0,
            'failed' => 0,
        );
    }

    public async function failed(): Awaitable<vec<\HackCompat\RawRow>> {
        return vec[];
    }

    public async function retry(string $_id): Awaitable<bool> {
        return false;
    }
}

async function broker_continuation_replay(
    \Illuminate\Database\Connection $db,
): Awaitable<void> {
    $transport = new ContinuationRedelivery();
    $seen = new \HH\Lib\Ref<vec<string>>(vec[]);
    $queue = new Hacklar\JobQueue(
        $db,
        $transport,
        null,
        null,
        'continuation-replay',
        'replay-broker',
    );
    $queue->manage(
        ContinuationRedelivery::SOURCE,
        async ($attempt, $payload) ==> {
            $seen->value[] = 'source '.$payload;
            $attempt->appendToChain(vec[
                shape(
                    'job' =>
                        shape('name' => 'replay.tail', 'payload' => $payload),
                ),
            ]);
        },
        $_ ==> shape('tries' => 1),
    );
    $queue->register('replay.tail', async $payload ==> {
        $seen->value[] = 'tail '.$payload;
    });
    await $queue->push(ContinuationRedelivery::SOURCE, 'ack fault');
    try {
        await $queue->workOne();
        invariant_violation(
            'Simulated broker acknowledgement loss should surface',
        );
    } catch (ContinuationAckLost $_) {
    }
    invariant(
        $seen->value === vec['source ack fault'],
        'Source ran once before acknowledgement loss',
    );
    invariant(
        await $queue->workOne(),
        'Redelivered source is acknowledged by its committed receipt',
    );
    invariant(
        $transport->sourceClaims === 2 &&
            $seen->value === vec['source ack fault'],
        'The exhausted redelivery did not invoke its handler',
    );
    invariant(
        await $queue->workOne(),
        'The committed continuation reached the broker',
    );
    invariant(
        !await $queue->workOne(),
        'The successful source staged one continuation',
    );
    invariant(
        $seen->value === vec['source ack fault', 'tail ack fault'],
        'Exactly the source and its continuation ran',
    );
}
