namespace Laravel\Workflow;
final class WorkflowCancelled extends \Exception {}

type WorkflowStepState = shape(
    'name' => string,
    'kind' => string,
    'generation' => int,
    'attempts' => int,
    'status' => string,
    'started_at' => int,
    'resume_at' => ?int,
    'error' => ?string,
);
type WorkflowInput =
    shape('payload' => string, 'context' => \Illuminate\Log\Context\Repository);
type WorkflowTransition =
    shape('run' => \Laravel\Workflow\WorkflowRunInfo, 'input' => ?string);

abstract final class WorkflowRuns {
    public static async function create(
        \Hacklar\Executor $db,
        string $candidate,
        string $name,
        ?string $key,
        bool $discard,
    ): Awaitable<string> {
        $hash = \hash(
            'sha256',
            $name."\0".($key is null ? 'random:'.$candidate : 'key:'.$key),
        ) as string;
        await \Hacklar\Writes::insert(
            $db,
            'lara_workflow_runs',
            vec[dict[
                'id' => $candidate,
                'request_key' => $hash,
                'name' => $name,
                'state' => $discard ? 'cancelled' : 'queued',
                'updated_at' => \time(),
            ]],
            dict['request_key' => $hash],
        );
        $query = \Hacklar\Sql::raw(
            'SELECT id FROM lara_workflow_runs WHERE request_key = ',
        )
            ->then(\Hacklar\Sql::value($hash));
        if (
            $db is \Hacklar\Transaction &&
            $db->dialect() === \Hacklar\Dialect::MYSQL
        )
            $query = $query->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        $row = (await $db->execute($query))['rows'][0] ?? null;
        return ($row['id'] ?? null) as string;
    }

    public static async function find(
        \Hacklar\Executor $db,
        string $id,
        bool $lock = false,
    ): Awaitable<?\Hacklar\RawRow> {
        $select = \Hacklar\Sql::raw(
            'SELECT id, name, state, resume_at, last_error, updated_at, retry_count FROM lara_workflow_runs WHERE id = ',
        )->then(\Hacklar\Sql::value($id));
        if ($lock && $db->dialect() === \Hacklar\Dialect::MYSQL)
            $select = $select->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        return (await $db->execute($select))['rows'][0] ?? null;
    }

    public static async function checkContext(
        \Hacklar\Executor $db,
        string $id,
        ?int $expectedRetry,
        ?\Laravel\Workflow\WorkflowLease $lease,
        bool $requireRun = true,
    ): Awaitable<?\Hacklar\RawRow> {
        $run = await self::find($db, $id, $db is \Hacklar\Transaction);
        if ($run is null) {
            if ($requireRun || $expectedRetry is nonnull || $lease is nonnull)
                throw new \Hacklar\HttpError(404, 'Workflow not found');
            return null;
        }
        if (
            ($run['state'] ?? null) === 'cancelled' ||
            (
                $expectedRetry is nonnull &&
                \Hacklar\Value::integer($run['retry_count'] ?? null) !==
                    $expectedRetry
            )
        ) throw new \Laravel\Workflow\WorkflowCancelled();
        if ($lease is nonnull) await $lease->check($db);
        return $run;
    }

    public static async function attributes(
        \Hacklar\Executor $db,
        string $id,
        dict<string, string> $values,
    ): Awaitable<void> {
        foreach ($values as $key => $value) {
            invariant(
                \HH\Lib\Regex\matches($key, re'/^[a-z0-9_.-]{1,80}$/D') &&
                    \HH\Lib\Str\length($value) <= 255,
                'Invalid workflow attribute',
            );
            await \Hacklar\Writes::insert(
                $db,
                'lara_workflow_attributes',
                vec[dict[
                    'run_id' => $id,
                    'label' => $key,
                    'contents' => $value,
                ]],
                dict['contents' => $value],
            );
        }
    }

    public static async function keepInput(
        \Hacklar\Executor $db,
        string $id,
        string $payload,
        int $at,
        bool $purge,
        string $queueRoute,
        ?string $context = null,
    ): Awaitable<void> {
        await \Hacklar\Writes::insert($db, 'lara_workflow_inputs', vec[dict[
            'run_id' => $id,
            'payload' => \base64_encode($payload),
            'recover_at' => $at,
            'queue_route' => $queueRoute,
            'purge_on_finish' => $purge ? 1 : 0,
            'run_context' => $context,
        ]]);
    }

    public static async function advance(
        \Illuminate\Database\Connection $db,
        string $id,
        string $legacyPayload,
        ?int $expectedRetry = null,
        ?string $expectedDelivery = null,
    ): Awaitable<?string> {
        $input = await self::advanceInput(
            $db,
            $id,
            $legacyPayload,
            $expectedRetry,
            $expectedDelivery,
        );
        return $input['payload'] ?? null;
    }

    public static async function advanceInput(
        \Illuminate\Database\Connection $db,
        string $id,
        string $legacyPayload,
        ?int $expectedRetry,
        ?string $expectedDelivery,
        ?\Laravel\Workflow\WorkflowLease $lease = null,
    ): Awaitable<?\Laravel\Workflow\WorkflowInput> {
        return await $db->transaction(
            async $tx ==> {
                $run = await self::find($tx, $id, true);
                if (
                    $run is null ||
                    (
                        $expectedRetry is nonnull &&
                        \Hacklar\Value::integer($run['retry_count'] ?? null) !==
                            $expectedRetry
                    ) ||
                    \HH\Lib\C\contains(
                        keyset['completed', 'cancelled', 'failed'],
                        ($run['state'] ?? null) as string,
                    )
                )
                    return null;
                $query = \Hacklar\Sql::raw(
                    'SELECT payload, active_delivery, run_context FROM lara_workflow_inputs WHERE run_id = ',
                )->then(\Hacklar\Sql::value($id));
                $row = (await $tx->execute($query))['rows'][0] ?? null;
                $value = ($row['payload'] ?? null) as ?string;
                $active = ($row['active_delivery'] ?? null) as ?string;
                if (
                    $expectedDelivery is nonnull &&
                    $active is nonnull &&
                    $expectedDelivery !== $active
                )
                    return null;
                if ($row is nonnull && $value is null) return null;
                await self::requireLease($tx, $lease);
                await self::update($tx, $id, 'running');
                await self::clearWaits($tx, $id);
                return shape(
                    'payload' => $value is null
                        ? $legacyPayload
                        : \base64_decode($value, true) as string,
                    'context' => self::decodeContext(
                        ($row['run_context'] ?? null) as ?string,
                    ),
                );
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private static function decodeContext(
        ?string $encoded,
    ): \Illuminate\Log\Context\Repository {
        if ($encoded is null) return new \Illuminate\Log\Context\Repository();
        list($context, $_payload) =
            \Illuminate\Log\Context\Repository::decode($encoded);
        return $context;
    }

    private static async function requireLease(
        \Hacklar\Transaction $tx,
        ?\Laravel\Workflow\WorkflowLease $lease,
    ): Awaitable<void> {
        if ($lease is nonnull) await $lease->check($tx);
    }

    // Register the suspended waits under the same run lock as message delivery.
    // A value that arrived after the read but before this transaction is visible.
    public static async function suspend(
        \Illuminate\Database\Connection $db,
        string $id,
        \Laravel\Workflow\WorkflowSuspended $wait,
        ?int $expectedRetry,
        ?\Laravel\Workflow\WorkflowLease $lease = null,
    ): Awaitable<?int> {
        return await $db->transaction(
            async $tx ==> {
                $run = await self::find($tx, $id, true);
                if (
                    $run is null ||
                    \HH\Lib\C\contains(
                        keyset['completed', 'cancelled', 'failed'],
                        ($run['state'] ?? null) as string,
                    ) ||
                    (
                        $expectedRetry is nonnull &&
                        \Hacklar\Value::integer($run['retry_count'] ?? null) !==
                            $expectedRetry
                    )
                )
                    return null;
                await self::requireLease($tx, $lease);
                await self::clearWaits($tx, $id);
                $resume = $wait->resumeAt;
                $deduped = dict[];
                foreach ($wait->waits as $target) {
                    $key = $target['key'].':'.(string)$target['position'];
                    $existing = $deduped[$key] ?? null;
                    $deadline = $target['deadline'] ?? null;
                    $previousDeadline = $existing['deadline'] ?? null;
                    if (
                        $existing is null ||
                        (
                            $previousDeadline is nonnull &&
                            ($deadline is null || $deadline > $previousDeadline)
                        )
                    )
                        $deduped[$key] = $target;
                }
                foreach ($deduped as $target) {
                    if (await self::alreadyDelivered($tx, $target)) {
                        $resume = \HH\Lib\Math\minva($resume, \time());
                        continue;
                    }
                    await \Hacklar\Writes::insert(
                        $tx,
                        'lara_workflow_waits',
                        vec[
                            dict[
                                'run_id' => $id,
                                'wait_key' => $target['key'],
                                'kind' => $target['kind'],
                                'position_no' => $target['position'],
                                'name' => \base64_encode($target['name']),
                                'deadline' => $target['deadline'] ?? null,
                            ],
                        ],
                    );
                }
                await self::update(
                    $tx,
                    $id,
                    'waiting',
                    $resume,
                    null,
                    $expectedRetry,
                );
                return $resume;
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private static async function alreadyDelivered(
        \Hacklar\Transaction $tx,
        \Laravel\Workflow\WorkflowWait $target,
    ): Awaitable<bool> {
        $key = \Hacklar\Sql::value($target['key']);
        $until = $target['deadline'] ?? null;
        if ($target['kind'] === 'signal') {
            $query = \Hacklar\Sql::raw(
                'SELECT id FROM lara_checkpoints WHERE result IS NOT NULL AND id = ',
            )->then($key);
            if ($until is nonnull)
                $query = $query->then(\Hacklar\Sql::raw(
                    ' AND NOT EXISTS (SELECT 1 FROM lara_workflow_signal_times t WHERE t.id = lara_checkpoints.id AND t.received_at > ',
                ))
                    ->then(\Hacklar\Sql::value($until))
                    ->then(\Hacklar\Sql::raw(')'));
        } else {
            $query = \Hacklar\Sql::raw(
                'SELECT inbox_id FROM lara_workflow_messages WHERE inbox_id = ',
            )->then($key)
                ->then(\Hacklar\Sql::raw(' AND position_no = '))
                ->then(\Hacklar\Sql::value($target['position']));
            if ($until is nonnull)
                $query = $query->then(\Hacklar\Sql::raw(' AND received_at <= '))
                    ->then(\Hacklar\Sql::value($until));
        }
        return (await $tx->execute($query))['rows'] !== vec[];
    }

    public static async function requestWake(
        \Hacklar\Transaction $tx,
        string $id,
        string $kind,
        string $key,
        int $position,
        int $received,
    ): Awaitable<void> {
        $now = \Hacklar\Sql::value($received);
        await $tx->execute(
            \Hacklar\Sql::raw('UPDATE lara_workflow_waits SET ready_at = ')
                ->then($now)
                ->then(
                    \Hacklar\Sql::raw(' WHERE ready_at IS NULL AND run_id = '),
                )
                ->then(\Hacklar\Sql::value($id))
                ->then(\Hacklar\Sql::raw(' AND kind = '))
                ->then(\Hacklar\Sql::value($kind))
                ->then(\Hacklar\Sql::raw(' AND wait_key = '))
                ->then(\Hacklar\Sql::value($key))
                ->then(\Hacklar\Sql::raw(' AND position_no = '))
                ->then(\Hacklar\Sql::value($position))
                ->then(
                    \Hacklar\Sql::raw(' AND (deadline IS NULL OR deadline >= '),
                )
                ->then($now)
                ->then(\Hacklar\Sql::raw(')')),
        );
    }

    private static function routeMatch(
        string $queueRoute,
        bool $acceptLegacyRoute,
    ): \Hacklar\Sql {
        $route = \Hacklar\Sql::compare(
            'queue_route',
            \Hacklar\Comparison::EQ,
            $queueRoute,
        );
        if ($acceptLegacyRoute)
            return \Hacklar\Sql::anyOf(
                vec[$route, \Hacklar\Sql::raw('queue_route IS NULL')],
            );
        return $route;
    }

    public static async function wakeCandidates(
        \Hacklar\Executor $db,
        string $queueRoute,
        bool $acceptLegacyRoute,
        int $limit,
    ): Awaitable<vec<string>> {
        invariant($limit > 0 && $limit <= 1000, 'Invalid workflow wake limit');
        $ready = await $db->execute(
            \Hacklar\Sql::raw(
                'SELECT w.run_id FROM lara_workflow_waits w JOIN lara_workflow_runs r ON r.id = w.run_id JOIN lara_workflow_inputs i ON i.run_id = w.run_id WHERE w.ready_at IS NOT NULL AND i.payload IS NOT NULL AND r.state = ',
            )
                ->then(\Hacklar\Sql::value('waiting'))
                ->then(\Hacklar\Sql::raw(' AND '))
                ->then(
                    self::routeMatch($queueRoute, $acceptLegacyRoute)->parens(),
                )
                ->then(\Hacklar\Sql::raw(
                    ' GROUP BY w.run_id ORDER BY MIN(w.ready_at), w.run_id LIMIT ',
                ))
                ->then(\Hacklar\Sql::value($limit)),
        );
        return \HH\Lib\Vec\map(
            $ready['rows'],
            $row ==> ($row['run_id'] ?? null) as string,
        );
    }

    // The caller stages the wake delivery in the same transaction.
    public static async function takeWake(
        \Hacklar\Transaction $tx,
        string $id,
        string $queueRoute,
        bool $acceptLegacyRoute,
    ): Awaitable<?shape('name' => string, 'generation' => int)> {
        $run = await self::find($tx, $id, true);
        if (($run['state'] ?? null) !== 'waiting') return null;
        $match = \Hacklar\Sql::raw(' WHERE run_id = ')->then(
            \Hacklar\Sql::value($id),
        );
        $ready = await $tx->execute(
            \Hacklar\Sql::raw('SELECT run_id FROM lara_workflow_waits')
                ->then($match)
                ->then(\Hacklar\Sql::raw(' AND ready_at IS NOT NULL LIMIT 1')),
        );
        if ($ready['rows'] === vec[]) return null;
        $input = await $tx->execute(
            \Hacklar\Sql::raw('SELECT run_id FROM lara_workflow_inputs')
                ->then($match)
                ->then(\Hacklar\Sql::raw(' AND payload IS NOT NULL AND '))
                ->then(
                    self::routeMatch($queueRoute, $acceptLegacyRoute)->parens(),
                ),
        );
        if ($input['rows'] === vec[]) return null;
        $now = \time();
        await self::clearWaits($tx, $id);
        await self::update($tx, $id, 'waiting', $now);
        await $tx->execute(
            \Hacklar\Sql::raw('UPDATE lara_workflow_inputs SET recover_at = ')
                ->then(\Hacklar\Sql::value($now))
                ->then($match),
        );
        return shape(
            'name' => ($run['name'] ?? null) as string,
            'generation' =>
                \Hacklar\Value::integer($run['retry_count'] ?? null),
        );
    }

    private static async function clearWaits(
        \Hacklar\Transaction $tx,
        string $id,
    ): Awaitable<void> {
        await $tx->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_workflow_waits WHERE run_id = ')
                ->then(\Hacklar\Sql::value($id)),
        );
    }

    public static async function setWakeDelivery(
        \Hacklar\Transaction $tx,
        string $id,
        string $delivery,
    ): Awaitable<void> {
        await \Hacklar\Writes::insert($tx, 'lara_workflow_wake_deliveries', vec[
            dict[
                'id' => $delivery,
                'run_id' => $id,
            ],
        ]);
        await $tx->execute(
            \Hacklar\Sql::raw(
                'UPDATE lara_workflow_inputs SET active_delivery = ',
            )
                ->then(\Hacklar\Sql::value($delivery))
                ->then(\Hacklar\Sql::raw(' WHERE run_id = '))
                ->then(\Hacklar\Sql::value($id)),
        );
    }

    public static async function activeWake(
        \Hacklar\Executor $db,
        string $id,
    ): Awaitable<?string> {
        $row = (
            await $db->execute(
                \Hacklar\Sql::raw(
                    'SELECT active_delivery FROM lara_workflow_inputs WHERE run_id = ',
                )
                    ->then(\Hacklar\Sql::value($id)),
            )
        )['rows'][0] ??
            null;
        return ($row['active_delivery'] ?? null) as ?string;
    }

    public static async function prepareRetry(
        \Hacklar\Transaction $tx,
        string $id,
        string $queueRoute,
        bool $acceptLegacyRoute,
    ): Awaitable<?string> {
        $run = await self::find($tx, $id, true);
        if (($run['state'] ?? null) !== 'failed') return null;
        $match = \Hacklar\Sql::raw(' WHERE run_id = ')->then(
            \Hacklar\Sql::value($id),
        );
        $route = self::routeMatch($queueRoute, $acceptLegacyRoute);
        $input = await $tx->execute(
            \Hacklar\Sql::raw('SELECT run_id FROM lara_workflow_inputs')
                ->then($match)
                ->then(\Hacklar\Sql::raw(' AND payload IS NOT NULL AND '))
                ->then($route->parens()),
        );
        if ($input['rows'] === vec[]) return null;
        $now = \time();
        await self::clearWaits($tx, $id);
        await $tx->execute(
            \Hacklar\Sql::raw(
                'UPDATE lara_workflow_steps SET generation = generation + 1, attempts = 0, status = ',
            )
                ->then(\Hacklar\Sql::value('pending'))
                ->then(\Hacklar\Sql::raw(', started_at = '))
                ->then(\Hacklar\Sql::value($now))
                ->then(\Hacklar\Sql::raw(', updated_at = '))
                ->then(\Hacklar\Sql::value($now))
                ->then(\Hacklar\Sql::raw(', resume_at = NULL, error = NULL'))
                ->then($match)
                ->then(\Hacklar\Sql::raw(' AND status = '))
                ->then(\Hacklar\Sql::value('failed')),
        );
        await $tx->execute(
            \Hacklar\Sql::raw('UPDATE lara_workflow_inputs SET recover_at = ')
                ->then(\Hacklar\Sql::value($now))
                ->then(
                    \Hacklar\Sql::raw(
                        ', result = NULL, active_delivery = NULL',
                    ),
                )
                ->then($match),
        );
        await $tx->execute(
            \Hacklar\Sql::raw(
                'UPDATE lara_workflow_runs SET retry_count = retry_count + 1, resume_at = NULL, last_error = NULL, state = ',
            )
                ->then(\Hacklar\Sql::value('queued'))
                ->then(\Hacklar\Sql::raw(', updated_at = '))
                ->then(\Hacklar\Sql::value($now))
                ->then(\Hacklar\Sql::raw(' WHERE id = '))
                ->then(\Hacklar\Sql::value($id)),
        );
        return ($run['name'] ?? null) as string;
    }

    public static async function stepState(
        \Hacklar\Executor $db,
        string $run,
        string $step,
    ): Awaitable<?\Laravel\Workflow\WorkflowStepState> {
        $query = \Hacklar\Sql::raw(
            'SELECT name, kind, generation, attempts, status, started_at, resume_at, error FROM lara_workflow_steps WHERE run_id = ',
        )->then(\Hacklar\Sql::value($run))
            ->then(\Hacklar\Sql::raw(' AND step_id = '))
            ->then(\Hacklar\Sql::value($step));
        $row = (await $db->execute($query))['rows'][0] ?? null;
        if ($row is null) return null;
        $resume = $row['resume_at'] ?? null;
        $error = $row['error'] ?? null;
        return shape(
            'name' => \base64_decode(($row['name'] ?? null) as string, true)
                as string,
            'kind' => ($row['kind'] ?? null) as string,
            'generation' => \Hacklar\Value::integer($row['generation'] ?? null),
            'attempts' => \Hacklar\Value::integer($row['attempts'] ?? null),
            'status' => ($row['status'] ?? null) as string,
            'started_at' => \Hacklar\Value::integer($row['started_at'] ?? null),
            'resume_at' =>
                $resume is null ? null : \Hacklar\Value::integer($resume),
            'error' => $error is null
                ? null
                : \base64_decode($error as string, true) as string,
        );
    }

    public static async function recordStep(
        \Hacklar\Transaction $tx,
        string $run,
        string $step,
        \Laravel\Workflow\WorkflowStepState $state,
    ): Awaitable<void> {
        $fields = \HH\Shapes::toDict($state);
        $fields['name'] = \base64_encode($state['name']);
        $error = $state['error'];
        if ($error is nonnull) $fields['error'] = \base64_encode($error);
        $fields['updated_at'] = \time();
        $row = $fields;
        $row['run_id'] = $run;
        $row['step_id'] = $step;
        await \Hacklar\Writes::insert(
            $tx,
            'lara_workflow_steps',
            vec[$row],
            $fields,
        );
    }

    public static async function finish(
        \Illuminate\Database\Connection $db,
        string $id,
        string $state,
        ?string $output = null,
        ?string $reason = null,
        ?int $expectedRetry = null,
        ?string $expectedDelivery = null,
    ): Awaitable<bool> {
        return (
            await self::transition(
                $db,
                $id,
                $state,
                $output,
                $reason,
                $expectedRetry,
                $expectedDelivery,
            )
        ) is nonnull;
    }

    public static async function cancel(
        \Illuminate\Database\Connection $db,
        \Laravel\Workflow\WorkflowEvents $events,
        string $id,
        ?string $reason = null,
        bool $split = false,
    ): Awaitable<bool> {
        $event = await self::transition(
            $db,
            $id,
            'cancelled',
            null,
            $reason,
            null,
            null,
            null,
            $split,
        );
        if ($event is null) return false;
        await $events->publishCancelled($event['run'], $reason);
        return true;
    }

    public static async function transition(
        \Illuminate\Database\Connection $db,
        string $id,
        string $state,
        ?string $output,
        ?string $reason,
        ?int $expectedRetry,
        ?string $expectedDelivery,
        ?\Laravel\Workflow\WorkflowLease $lease = null,
        bool $split = false,
    ): Awaitable<?\Laravel\Workflow\WorkflowTransition> {
        return await $db->transaction(
            async $tx ==> {
                $run = await self::find($tx, $id, true);
                if ($run is null) return null;
                $match = \Hacklar\Sql::raw(' WHERE run_id = ')->then(
                    \Hacklar\Sql::value($id),
                );
                $row = (
                    await $tx->execute(
                        \Hacklar\Sql::raw(
                            'SELECT payload, purge_on_finish, active_delivery, run_context FROM lara_workflow_inputs',
                        )->then($match),
                    )
                )['rows'][0] ??
                    null;
                $active = ($row['active_delivery'] ?? null) as ?string;
                if (
                    $expectedDelivery is nonnull &&
                    $active is nonnull &&
                    $active !== $expectedDelivery
                )
                    return null;
                await self::requireLease($tx, $lease);
                if (
                    !await self::update(
                        $tx,
                        $id,
                        $state,
                        null,
                        $reason,
                        $expectedRetry,
                    )
                ) return null;
                await self::clearWaits($tx, $id);
                $purge =
                    \Hacklar\Value::integer($row['purge_on_finish'] ?? 0) === 1;
                if (
                    \HH\Lib\C\contains(
                        keyset['completed', 'failed', 'cancelled'],
                        $state,
                    )
                ) {
                    if ($split)
                        await \Laravel\Workflow\WorkflowDispatches::forgetRun(
                            $tx,
                            $id,
                        );
                    await \Laravel\Workflow\WorkflowStarts::release($tx, $id);
                    await \Laravel\Workflow\WorkflowTokens::release(
                        $tx,
                        $id,
                        $state !== 'failed' || $purge,
                    );
                }
                $value = ($row['payload'] ?? null) as ?string;
                $terminal = shape(
                    'run' => new \Laravel\Workflow\WorkflowRunInfo(
                        $id,
                        ($run['name'] ?? null) as string,
                        \Hacklar\Value::integer($run['retry_count'] ?? 0),
                        self::decodeContext(
                            ($row['run_context'] ?? null) as ?string,
                        ),
                    ),
                    'input' => $value is null
                        ? null
                        : \base64_decode($value, true) as string,
                );
                if ($purge) {
                    await self::clearData($tx, $id);
                    await $tx->execute(
                        \Hacklar\Sql::raw(
                            'UPDATE lara_workflow_inputs SET payload = NULL, result = NULL, run_context = NULL',
                        )->then($match),
                    );
                } else if ($row is nonnull && $output is nonnull) {
                    await $tx->execute(
                        \Hacklar\Sql::raw(
                            'UPDATE lara_workflow_inputs SET result = ',
                        )
                            ->then(\Hacklar\Sql::value(\base64_encode($output)))
                            ->then($match),
                    );
                }
                return $terminal;
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    public static async function recordRetry(
        \Illuminate\Database\Connection $db,
        string $id,
        int $generation,
        string $error,
        \Laravel\Workflow\WorkflowLease $lease,
    ): Awaitable<void> {
        await $db->transaction(
            async $tx ==> {
                $run = await self::find($tx, $id, true);
                if (($run['state'] ?? null) !== 'running') return;
                await self::requireLease($tx, $lease);
                await self::update(
                    $tx,
                    $id,
                    'retrying',
                    null,
                    $error,
                    $generation,
                );
            },
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    public static async function show(
        \Hacklar\Executor $db,
        string $id,
    ): Awaitable<?\Hacklar\RawRow> {
        $run = await self::find($db, $id);
        if ($run is null) return null;
        $rows = await $db->execute(
            \Hacklar\Sql::raw(
                'SELECT label, contents FROM lara_workflow_attributes WHERE run_id = ',
            )->then(\Hacklar\Sql::value($id))
                ->then(\Hacklar\Sql::raw(' ORDER BY label')),
        );
        $attributes = dict[];
        foreach ($rows['rows'] as $row)
            $attributes[($row['label'] ?? null) as string] = (
                $row['contents'] ?? null
            ) as string;
        $run['attributes'] = $attributes;
        $data = (
            await $db->execute(
                \Hacklar\Sql::raw(
                    'SELECT payload, result FROM lara_workflow_inputs WHERE run_id = ',
                )
                    ->then(\Hacklar\Sql::value($id)),
            )
        )['rows'][0] ??
            null;
        if ($data is nonnull) {
            $run['purged'] = ($data['payload'] ?? null) is null;
            foreach (
                dict['input' => 'payload', 'output' => 'result'] as
                    $field => $key
            ) {
                $encoded = ($data[$key] ?? null) as ?string;
                if ($encoded is null) continue;
                $value = \base64_decode($encoded, true) as string;
                if (\preg_match('//u', $value) === 1) $run[$field] = $value;
                else $run[$field.'_base64'] = $encoded;
            }
        }
        $steps = (
            await $db->execute(
                \Hacklar\Sql::raw(
                    'SELECT name, kind, generation, attempts, status, started_at, updated_at, resume_at, error FROM lara_workflow_steps WHERE run_id = ',
                )
                    ->then(\Hacklar\Sql::value($id))
                    ->then(\Hacklar\Sql::raw(' ORDER BY started_at, step_id')),
            )
        )['rows'];
        $run['steps'] = \HH\Lib\Vec\map($steps, $step ==> {
            foreach (
                vec['generation', 'attempts', 'started_at', 'updated_at'] as
                    $field
            )
                $step[$field] = \Hacklar\Value::integer($step[$field] ?? null);
            $resume = $step['resume_at'] ?? null;
            if ($resume is nonnull)
                $step['resume_at'] = \Hacklar\Value::integer($resume);
            foreach (vec['name', 'error'] as $field) {
                $encoded = ($step[$field] ?? null) as ?string;
                if ($encoded is null) continue;
                $value = \base64_decode($encoded, true) as string;
                if (\preg_match('//u', $value) === 1) $step[$field] = $value;
                else {
                    unset($step[$field]);
                    $step[$field.'_base64'] = $encoded;
                }
            }
            return $step;
        });
        $pending = await $db->execute(
            \Hacklar\Sql::raw(
                'SELECT name, kind, position_no, deadline, ready_at FROM lara_workflow_waits WHERE run_id = ',
            )
                ->then(\Hacklar\Sql::value($id))
                ->then(
                    \Hacklar\Sql::raw(' ORDER BY kind, wait_key, position_no'),
                ),
        );
        $run['waits'] = \HH\Lib\Vec\map($pending['rows'], $wait ==> {
            $encoded = ($wait['name'] ?? null) as string;
            $name = \base64_decode($encoded, true) as string;
            if (\preg_match('//u', $name) === 1) $wait['name'] = $name;
            else {
                unset($wait['name']);
                $wait['name_base64'] = $encoded;
            }
            foreach (vec['position_no', 'deadline', 'ready_at'] as $field) {
                $value = $wait[$field] ?? null;
                if ($value is nonnull)
                    $wait[$field] = \Hacklar\Value::integer($value);
            }
            return $wait;
        });
        return $run;
    }

    public static async function owns(
        \Hacklar\Executor $db,
        string $id,
        string $kind,
        string $key,
    ): Awaitable<void> {
        await \Hacklar\Writes::insert(
            $db,
            'lara_workflow_data',
            vec[dict['run_id' => $id, 'kind' => $kind, 'data_key' => $key]],
            dict['data_key' => $key],
        );
    }

    public static async function retired(
        \Hacklar\Executor $db,
        string $id,
    ): Awaitable<bool> {
        $row = await $db->execute(
            \Hacklar\Sql::raw(
                'SELECT id FROM lara_retired_workflows WHERE id = ',
            )
                ->then(\Hacklar\Sql::value($id)),
        );
        return $row['rows'] !== vec[];
    }

    private static async function clearData(
        \Hacklar\Transaction $tx,
        string $id,
    ): Awaitable<void> {
        await $tx->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_workflow_steps WHERE run_id = ')
                ->then(\Hacklar\Sql::value($id)),
        );
        $keys = \Hacklar\Sql::raw(
            ' IN (SELECT data_key FROM lara_workflow_data WHERE run_id = ',
        )->then(\Hacklar\Sql::value($id))
            ->then(\Hacklar\Sql::raw(' AND kind = '));
        await $tx->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_checkpoints WHERE id')
                ->then($keys)
                ->then(\Hacklar\Sql::value('checkpoint'))
                ->then(\Hacklar\Sql::raw(')')),
        );
        await $tx->execute(
            \Hacklar\Sql::raw(
                'DELETE FROM lara_workflow_messages WHERE inbox_id',
            )
                ->then($keys)
                ->then(\Hacklar\Sql::value('inbox'))
                ->then(\Hacklar\Sql::raw(')')),
        );
    }

    public static async function prune(
        \Illuminate\Database\Connection $db,
        int $before,
        bool $split = false,
    ): Awaitable<int> {
        invariant($before <= \time(), 'Cutoff cannot be in the future');
        $done = \Hacklar\Sql::inList(
            'state',
            vec['completed', 'cancelled', 'failed'],
        )
            ->then(\Hacklar\Sql::raw(' AND updated_at <= '))
            ->then(\Hacklar\Sql::value($before));
        $count = 0;
        do {
            $candidates = await $db->execute(
                \Hacklar\Sql::raw('SELECT id FROM lara_workflow_runs WHERE ')
                    ->then($done)
                    ->then(
                        \Hacklar\Sql::raw(' ORDER BY updated_at,id LIMIT 100'),
                    ),
            );
            foreach ($candidates['rows'] as $row) {
                $id = ($row['id'] ?? null) as string;
                $count += await $db->transaction(
                    async $tx ==> {
                        $run = await self::find($tx, $id, true);
                        if (
                            $run is null ||
                            !\HH\Lib\C\contains(
                                keyset['failed', 'completed', 'cancelled'],
                                ($run['state'] ?? null) as string,
                            ) ||
                            \Hacklar\Value::integer(
                                $run['updated_at'] ?? null,
                            ) >
                                $before
                        ) return 0;
                        $match = \Hacklar\Sql::raw(' WHERE id = ')->then(
                            \Hacklar\Sql::value($id),
                        );
                        await self::clearWaits($tx, $id);
                        await \Laravel\Workflow\WorkflowStarts::release(
                            $tx,
                            $id,
                        );
                        await \Laravel\Workflow\WorkflowTokens::release(
                            $tx,
                            $id,
                            true,
                        );
                        await self::clearData($tx, $id);
                        if ($split)
                            await \Laravel\Workflow\WorkflowDispatches::forgetRun(
                                $tx,
                                $id,
                            );
                        else await self::pruneDeliveries($tx, $id, $match);
                        await \Hacklar\Writes::insert(
                            $tx,
                            'lara_retired_workflows',
                            vec[dict['id' => $id]],
                        );
                        await $tx->execute(
                            \Hacklar\Sql::raw(
                                'DELETE FROM lara_workflow_attributes WHERE run_id = ',
                            )
                                ->then(\Hacklar\Sql::value($id)),
                        );
                        await $tx->execute(
                            \Hacklar\Sql::raw(
                                'DELETE FROM lara_workflow_data WHERE run_id = ',
                            )
                                ->then(\Hacklar\Sql::value($id)),
                        );
                        await $tx->execute(
                            \Hacklar\Sql::raw('DELETE FROM lara_workflow_runs')
                                ->then($match),
                        );
                        return 1;
                    },
                    1,
                    $db->dialect() === \Hacklar\Dialect::SQLITE,
                );
            }
        } while (\HH\Lib\C\count($candidates['rows']) === 100);
        return $count;
    }

    private static async function pruneDeliveries(
        \Hacklar\Transaction $tx,
        string $id,
        \Hacklar\Sql $match,
    ): Awaitable<void> {
        $deliveries = $match
            ->then(\Hacklar\Sql::raw(
                ' OR id IN (SELECT id FROM lara_workflow_deliveries WHERE run_id = ',
            ))
            ->then(\Hacklar\Sql::value($id))
            ->then(\Hacklar\Sql::raw(
                ') OR id IN (SELECT id FROM lara_workflow_wake_deliveries WHERE run_id = ',
            ))
            ->then(\Hacklar\Sql::value($id))
            ->then(\Hacklar\Sql::raw(')'));
        foreach (
            vec['lara_jobs', 'lara_queue_outbox', 'lara_sqs_jobs'] as $table
        )
            await $tx->execute(
                \Hacklar\Sql::raw('DELETE FROM ')
                    ->then(\Hacklar\Sql::identifier($table))
                    ->then($deliveries),
            );
    }

    public static async function recent(
        \Hacklar\Executor $db,
        int $limit = 100,
        dict<string, string> $matching = dict[],
        ?string $state = null,
        ?string $name = null,
    ): Awaitable<vec<\Hacklar\RawRow>> {
        invariant($limit > 0 && $limit <= 1000, 'Invalid workflow list limit');
        $sql = \Hacklar\Sql::raw(
            'SELECT id, name, state, resume_at, last_error, updated_at FROM lara_workflow_runs',
        );
        $conditions = vec[];
        if ($state is nonnull)
            $conditions[] =
                \Hacklar\Sql::compare('state', \Hacklar\Comparison::EQ, $state);
        if ($name is nonnull)
            $conditions[] =
                \Hacklar\Sql::compare('name', \Hacklar\Comparison::EQ, $name);
        foreach ($matching as $key => $value)
            $conditions[] = \Hacklar\Sql::raw(
                'id IN (SELECT run_id FROM lara_workflow_attributes WHERE label = ',
            )->then(\Hacklar\Sql::value($key))
                ->then(\Hacklar\Sql::raw(' AND contents = '))
                ->then(\Hacklar\Sql::value($value))
                ->then(\Hacklar\Sql::raw(')'));
        if ($conditions !== vec[])
            $sql = $sql->then(\Hacklar\Sql::raw(' WHERE '))
                ->then(\Hacklar\Sql::allOf($conditions));
        return (
            await $db->execute(
                $sql->then(
                    \Hacklar\Sql::raw(
                        ' ORDER BY updated_at DESC, id DESC LIMIT ',
                    ),
                )
                    ->then(\Hacklar\Sql::value($limit)),
            )
        )['rows'];
    }

    public static async function update(
        \Hacklar\Executor $db,
        string $id,
        string $state,
        ?int $resumeAt = null,
        ?string $error = null,
        ?int $expectedRetry = null,
    ): Awaitable<bool> {
        $sql = \Hacklar\Sql::raw('UPDATE lara_workflow_runs SET state = ')
            ->then(\Hacklar\Sql::value($state))
            ->then(\Hacklar\Sql::raw(', resume_at = '))
            ->then(\Hacklar\Sql::value($resumeAt))
            ->then(\Hacklar\Sql::raw(', last_error = '))
            ->then(\Hacklar\Sql::value($error))
            ->then(\Hacklar\Sql::raw(', updated_at = '))
            ->then(\Hacklar\Sql::value(\time()))
            ->then(\Hacklar\Sql::raw(' WHERE id = '))
            ->then(\Hacklar\Sql::value($id))
            ->then(\Hacklar\Sql::raw(' AND state NOT IN ('))
            ->then(\Hacklar\Sql::value('completed'))
            ->then(\Hacklar\Sql::raw(', '))
            ->then(\Hacklar\Sql::value('cancelled'))
            ->then(\Hacklar\Sql::raw(', '))
            ->then(\Hacklar\Sql::value('failed'))
            ->then(\Hacklar\Sql::raw(')'));
        if ($expectedRetry is nonnull)
            $sql = $sql->then(\Hacklar\Sql::raw(' AND retry_count = '))
                ->then(\Hacklar\Sql::value($expectedRetry));
        $result = await $db->execute($sql);
        return $result['affected'] === 1;
    }
}
