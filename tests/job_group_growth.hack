namespace Hacklar\Test;

use namespace Hacklar;

async function nested_job_group_growth(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
): Awaitable<void> {
    await append_nested_group($db, $queue, true);
    await append_nested_group($db, $queue, false);
    await extend_managed_chain($db, $queue);
    await extend_batch_from_branch($queue);
    await discard_unsuccessful_group_growth($queue);
    await grow_and_cancel_batch($queue);
    await settle_prepended_group_tail($db, $queue, false);
    await settle_prepended_group_tail($db, $queue, true);
    $queue->effects = dict[];
    $queue->policy = dict[];
}

function inherited_growth_job(string $value): Hacklar\GroupStep {
    return
        shape('job' => shape('name' => 'nested.record', 'payload' => $value));
}

async function stored_growth_item(
    \Illuminate\Database\Connection $db,
    string $group,
    string $payload,
): Awaitable<(int, ?string)> {
    $result = await $db->execute(
        Hacklar\Sql::raw(
            'SELECT position_no, active_delivery FROM lara_job_items WHERE group_id = ',
        )
            ->then(Hacklar\Sql::value($group))
            ->then(Hacklar\Sql::raw(' AND payload = '))
            ->then(Hacklar\Sql::value(\base64_encode($payload))),
    );
    $row = $result['rows'][0];
    return tuple(
        Hacklar\Value::integer($row['position_no'] ?? null),
        ($row['active_delivery'] ?? null) as ?string,
    );
}

async function append_nested_group(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
    bool $flat,
): Awaitable<void> {
    $queue->calls = vec[];
    $groups = $queue->origin->groups();
    $head = nested_entry('append head', NESTED_ORIGIN);
    $tail = shape('name' => 'nested.record', 'payload' => 'existing tail');
    $done = nested_entry('append then', NESTED_ORIGIN);
    $options = shape(
        'connection' => nested_member_connection(),
        'queue' => NESTED_MEMBERS,
    );
    if ($flat) {
        $id = await $groups->dispatch(
            Hacklar\JobGroupMode::CHAIN,
            vec[$head, $tail],
            $done,
            null,
            $options,
        );
    } else {
        $id = await $groups->dispatchPlan(new Hacklar\JobGroupPlan(
            Hacklar\JobGroupMode::CHAIN,
            vec[shape('job' => $head), shape('job' => $tail)],
            $done,
            $options,
        ));
    }
    invariant(
        await $queue->origin->workOne(),
        'Run a head before appending to an active chain',
    );
    list($position, $physical) =
        await stored_growth_item($db, $id, 'existing tail');
    invariant(
        $position === 1 && $physical is nonnull && $physical !== '',
        'The original tail already has a physical delivery',
    );
    $child = new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[inherited_growth_job('appended child')],
        nested_entry('appended callback', NESTED_CALLBACKS),
    );
    $steps = vec[shape('group' => $child)];
    try {
        await $db->transaction(async $tx ==> {
            await $groups->appendSteps($id, $steps, $tx);
            throw new NestedGroupRollback();
        });
    } catch (NestedGroupRollback $_) {
    }
    invariant(
        await $groups->children($id) === vec[],
        'Rollback discards the added subtree',
    );
    await $groups->appendSteps($id, $steps);
    invariant(
        await stored_growth_item($db, $id, 'existing tail') ===
            tuple($position, $physical),
        'Appending does not replace the staged tail',
    );
    invariant(
        !await $queue->origin->workOne(),
        'Appended steps retain the original group member defaults',
    );
    invariant(
        await $queue->members->workOne(),
        'The existing tail runs on its stored lane',
    );
    invariant(
        await $queue->members->workOne(),
        'The appended child inherits that lane',
    );
    invariant(
        !await $queue->origin->workOne(),
        'Root success waits for the appended callback',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'Complete the appended child callback',
    );
    invariant(
        await $queue->origin->workOne(),
        'Run the original root callback',
    );
    invariant(
        $queue->names() ===
            vec[
                'append head',
                'existing tail',
                'appended child',
                'appended callback',
                'append then',
            ] &&
            $queue->calls[1][1]->id === $physical &&
            $queue->calls[2][1]->connection === nested_member_connection() &&
            $queue->calls[2][1]->queue === NESTED_MEMBERS,
        'Both graph and legacy appends retain lane, delivery, and callback order',
    );
}

async function extend_managed_chain(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->effects['arrange'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        $pre = new Hacklar\JobGroupPlan(
            Hacklar\JobGroupMode::BATCH,
            vec[nested_job('prepended batch', NESTED_MEMBERS)],
            nested_entry('prepended callback', NESTED_CALLBACKS),
        );
        $attempt->prependToChain(
            vec[nested_job('first prepend', NESTED_ORIGIN)],
        );
        $attempt->prependToChain(vec[shape('group' => $pre)]);
        $attempt->appendToChain(
            vec[nested_job('appended tail', NESTED_MEMBERS)],
        );
    };
    $groups = $queue->origin->groups();
    $id = await $groups->dispatchPlan(new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::CHAIN,
        vec[
            nested_job('arrange', NESTED_ORIGIN),
            nested_job('original tail', NESTED_ORIGIN),
        ],
    ));
    $head = await stored_growth_item($db, $id, 'arrange');
    $tail = await stored_growth_item($db, $id, 'original tail');
    invariant(
        await $queue->origin->workOne(),
        'The chain member requests prepend and append',
    );
    invariant(
        await stored_growth_item($db, $id, 'arrange') === $head &&
            $queue->calls[0][1]->id === $head[1] &&
            $queue->calls[0][1]->chainId() === $id,
        'The running member keeps its physical identity and chain position',
    );
    invariant(
        await stored_growth_item($db, $id, 'original tail') === $tail,
        'Prepending leaves the dormant tail position untouched',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The last prepend takes priority over earlier prepends and the old tail',
    );
    invariant(
        await $queue->members->workOne(),
        'Run the prepended nested batch',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The remaining chain waits for the prepended batch callback',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'Run prepended batch callback',
    );
    invariant(await $queue->origin->workOne(), 'Run the earlier prepend');
    invariant(await $queue->origin->workOne(), 'Run the original tail');
    invariant(
        await $queue->members->workOne(),
        'Run the new append after the old tail',
    );
    $progress = (await $groups->progress($id)) as nonnull;
    invariant(
        $progress['finished'] &&
            $progress['total'] === 5 &&
            $queue->names() ===
                vec[
                    'arrange',
                    'prepended batch',
                    'prepended callback',
                    'first prepend',
                    'original tail',
                    'appended tail',
                ],
        'Chain growth preserves durable identities and the requested execution order',
    );
}

async function extend_batch_from_branch(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->effects['branch loader'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        $attempt->addStepsToBatch(vec[shape(
            'group' => new Hacklar\JobGroupPlan(
                Hacklar\JobGroupMode::CHAIN,
                vec[
                    nested_job('new branch head', NESTED_MEMBERS),
                    nested_job('new branch tail', NESTED_MEMBERS),
                ],
            ),
        )]);
    };
    $groups = $queue->origin->groups();
    $id = await $groups->dispatchPlan(new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[shape(
            'group' => new Hacklar\JobGroupPlan(
                Hacklar\JobGroupMode::CHAIN,
                vec[
                    nested_job('branch loader', NESTED_ORIGIN),
                    nested_job('old branch tail', NESTED_ORIGIN),
                ],
            ),
        )],
        nested_entry('grown batch then', NESTED_CALLBACKS),
    ));
    invariant(
        await $queue->origin->workOne(),
        'A chain member grows its enclosing batch',
    );
    invariant(
        await $queue->members->workOne(),
        'The added branch runs independently of the first branch',
    );
    invariant(
        await $queue->origin->workOne(),
        'The first branch continues independently',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'The batch still needs the added branch tail',
    );
    invariant(await $queue->members->workOne(), 'The added branch finishes');
    invariant(
        await $queue->callbacks->workOne(),
        'The batch callback follows both branches',
    );
    $progress = (await $groups->progress($id)) as nonnull;
    $branch = $queue->calls[0][1];
    $added = $queue->calls[1][1];
    invariant(
        $progress['finished'] &&
            $progress['total'] === 4 &&
            $progress['completed'] === 4 &&
            $branch->batchId() === $id &&
            $added->batchId() === $id &&
            $branch->chainId() is nonnull &&
            $added->chainId() is nonnull &&
            $added->chainId() !== $branch->chainId() &&
            $queue->calls[3][1]->chainId() === $added->chainId() &&
            $queue->names() ===
                vec[
                    'branch loader',
                    'new branch head',
                    'old branch tail',
                    'new branch tail',
                    'grown batch then',
                ],
        'Both chains belong to the enclosing batch while retaining independent chain IDs',
    );
}

async function discard_unsuccessful_group_growth(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $groups = $queue->origin->groups();
    $queue->calls = vec[];
    $queue->effects['mutation failure'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        $attempt->appendToChain(
            vec[nested_job('failed requested job', NESTED_ORIGIN)],
        );
        $attempt->addStepsToBatch(
            vec[nested_job('failed batch addition', NESTED_ORIGIN)],
        );
        throw new Hacklar\FailJob('Discard planned mutation');
    };
    $failed = await $groups->dispatchPlan(new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[nested_job('mutation failure', NESTED_MEMBERS)],
        null,
        shape('allow_failures' => true),
    ));
    await expect_job_failure<Hacklar\FailJob>($queue->members);
    $failure = (await $groups->progress($failed)) as nonnull;
    $children = await $groups->children($failed);
    invariant(
        $failure['finished'] &&
            $failure['total'] === 1 &&
            $failure['failed'] === 1 &&
            $children === vec[],
        'A failed direct member cannot add batch or continuation work',
    );
    invariant(
        !await $queue->origin->workOne(),
        'A failed managed attempt stages no requested jobs',
    );

    $queue->calls = vec[];
    $queue->policy['mutation release'] = shape('tries' => 2);
    $queue->effects['mutation release'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        if ($attempt->number === 1) {
            $attempt->prependToChain(
                vec[nested_job('released mutation', NESTED_ORIGIN)],
            );
            $attempt->addStepsToBatch(
                vec[nested_job('released batch addition', NESTED_ORIGIN)],
            );
            throw new Hacklar\ReleaseJob(0);
        }
        $attempt->prependToChain(vec[nested_job('scoped head', NESTED_ORIGIN)]);
        $attempt->appendToChain(vec[nested_job('scoped tail', NESTED_ORIGIN)]);
    };
    $released = await $groups->dispatchPlan(new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[nested_job('mutation release', NESTED_MEMBERS)],
        nested_entry('scoped then', NESTED_CALLBACKS),
    ));
    invariant(
        await $queue->members->workOne(),
        'A direct batch member releases its first attempt',
    );
    $initial = (await $groups->progress($released)) as nonnull;
    invariant(
        $initial['total'] === 1 && !$initial['finished'],
        'A released attempt leaves group membership unchanged',
    );
    invariant(
        !await $queue->origin->workOne(),
        'The released attempt stages no mutation',
    );
    invariant(
        await $queue->members->workOne(),
        'The successful second attempt creates a scoped continuation',
    );
    invariant(await $queue->origin->workOne(), 'Run the scoped head');
    invariant(await $queue->origin->workOne(), 'Run the scoped tail');
    invariant(
        !await $queue->origin->workOne(),
        'The discarded release additions stayed absent',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'Scoped continuation gates batch completion',
    );
    $progress = (await $groups->progress($released)) as nonnull;
    $direct = $queue->calls[1][1];
    $scoped = $queue->calls[2][1];
    invariant(
        $direct->chainId() is null &&
            $direct->number === 2 &&
            $scoped->batchId() === $released &&
            $scoped->chainId() is nonnull &&
            $scoped->chainId() === $queue->calls[3][1]->chainId() &&
            $progress['finished'] &&
            $progress['total'] === 3 &&
            $progress['completed'] === 3 &&
            $queue->names() ===
                vec[
                    'mutation release',
                    'mutation release',
                    'scoped head',
                    'scoped tail',
                    'scoped then',
                ],
        'Successful mutations from a direct batch leaf create one scoped chain',
    );
}

async function grow_and_cancel_batch(
    NestedGroupFixture $queue,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->effects['grow then cancel'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        $neverStarted = new Hacklar\JobGroupPlan(
            Hacklar\JobGroupMode::BATCH,
            vec[nested_job('cancel addition', NESTED_MEMBERS)],
            null,
            shape(
                'finally' => vec[
                    nested_entry('cancel addition finally', NESTED_CALLBACKS),
                ],
            ),
        );
        $attempt->addStepsToBatch(vec[shape(
            'group' => new Hacklar\JobGroupPlan(
                Hacklar\JobGroupMode::CHAIN,
                vec[
                    shape('group' => $neverStarted),
                    nested_job('cancel addition tail', NESTED_MEMBERS),
                ],
            ),
        )]);
        $attempt->cancelBatch();
    };
    $groups = $queue->origin->groups();
    $id = await $groups->dispatchPlan(new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[
            nested_job('grow then cancel', NESTED_ORIGIN),
            nested_job('cancel old sibling', NESTED_MEMBERS),
        ],
        nested_entry('cancel then', NESTED_CALLBACKS),
        shape(
            'finally' =>
                vec[nested_entry('cancel growth finally', NESTED_CALLBACKS)],
        ),
    ));
    invariant(
        await $queue->origin->workOne(),
        'One attempt adds a subtree and cancels the batch',
    );
    await $queue->members->workOne();
    invariant(
        !await $queue->members->workOne(),
        'Cancellation never stages the added subtree',
    );
    invariant(
        await $queue->callbacks->workOne(),
        'The enclosing batch runs finally',
    );
    invariant(
        !await $queue->callbacks->workOne(),
        'The new dormant child runs no callback',
    );
    $state = (await $groups->progress($id)) as nonnull;
    invariant(
        $state['finished'] &&
            $state['cancelled'] &&
            $state['total'] === 4 &&
            $state['completed'] === 1 &&
            $queue->names() ===
                vec['grow then cancel', 'cancel growth finally'],
        'Cancellation retains the new steps in totals and skips all remaining work',
    );
}

async function settle_prepended_group_tail(
    \Illuminate\Database\Connection $db,
    NestedGroupFixture $queue,
    bool $missing,
): Awaitable<void> {
    $queue->calls = vec[];
    $queue->fail = $missing ? keyset[] : keyset['prepended failure'];
    $inserted = nested_entry('prepended failure', NESTED_MEMBERS);
    if ($missing) {
        $user =
            await created_worker_user($db, 85129, 'Prepended model fixture');
        await $user->delete();
        $inserted = $queue->missing->entry($user);
        $inserted['queue'] = NESTED_MEMBERS;
        $inserted['connection'] = nested_member_connection();
    }
    $queue->effects['prepend loader'] = async (
        Hacklar\JobAttempt $attempt,
        string $_value,
    ) ==> {
        $attempt->prependToChain(vec[shape('job' => $inserted)]);
    };
    $groups = $queue->origin->groups();
    $batch = await $groups->dispatchPlan(new Hacklar\JobGroupPlan(
        Hacklar\JobGroupMode::BATCH,
        vec[shape(
            'group' => new Hacklar\JobGroupPlan(
                Hacklar\JobGroupMode::CHAIN,
                vec[
                    nested_job('prepend loader', NESTED_ORIGIN),
                    nested_job('old logical tail', NESTED_ORIGIN),
                ],
            ),
        )],
        nested_entry('prepend settlement then', NESTED_CALLBACKS),
        shape('allow_failures' => true),
    ));
    $branch = await nested_child_id($groups, $batch, 0);
    invariant(
        await $queue->origin->workOne(),
        'The first member prepends a new logical head',
    );
    list($tailPosition, $_tailDelivery) =
        await stored_growth_item($db, $branch, 'old logical tail');
    list($insertedPosition, $_insertedDelivery) =
        await stored_growth_item($db, $branch, $inserted['payload']);
    invariant(
        $tailPosition < $insertedPosition,
        'The later logical tail has the earlier physical position',
    );
    if ($missing) {
        invariant(
            await $queue->members->workOne(),
            'A missing model skips the prepended step',
        );
        invariant(
            !await $queue->origin->workOne(),
            'Missing-model skip also skips the older physical tail',
        );
    } else {
        await expect_job_failure<Hacklar\FailJob>($queue->members);
        $held = (await $groups->progress($batch)) as nonnull;
        invariant(
            $held['finished'] &&
                $held['total'] === 3 &&
                $held['completed'] === 2 &&
                $held['failed'] === 1,
            'A prepended failure holds the logically later tail and settles the batch',
        );
        invariant(
            !await $queue->origin->workOne(),
            'A held tail does not run after failure',
        );
        invariant(
            !await $queue->callbacks->workOne(),
            'Failure suppresses the batch success callback',
        );
        $queue->fail = keyset[];
        invariant(
            await $groups->retryFailed($batch) === 1,
            'Retry the prepended member only',
        );
        invariant(
            !await $queue->origin->workOne(),
            'The older physical tail waits for retry success',
        );
        invariant(
            await $queue->members->workOne(),
            'The prepended member succeeds on retry',
        );
        invariant(
            !await $queue->callbacks->workOne(),
            'The recovered batch still waits for the old tail',
        );
        invariant(
            await $queue->origin->workOne(),
            'Resume the held logical suffix',
        );
    }
    invariant(
        await $queue->callbacks->workOne(),
        'The finished batch runs its success callback',
    );
    $final = (await $groups->progress($batch)) as nonnull;
    $expected = $missing
        ? vec['prepend loader', 'prepend settlement then']
        : vec[
            'prepend loader',
            'prepended failure',
            'prepended failure',
            'old logical tail',
            'prepend settlement then',
        ];
    invariant(
        $final['finished'] &&
            $final['total'] === 3 &&
            $final['completed'] === 3 &&
            $final['failed'] === 0 &&
            $queue->names() === $expected,
        'Settling a prepended step uses logical order for skipped and retried suffixes',
    );
}
