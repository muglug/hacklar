namespace Lara;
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
    shape('run' => \Lara\WorkflowRunInfo, 'input' => ?string);

abstract final class WorkflowRuns {
    public static async function create(
        \Lara\Executor $db,
        string $candidate,
        string $name,
        ?string $key,
        bool $discard,
    ): Awaitable<string> {
        $hash = \hash(
            'sha256',
            $name."\0".($key is null ? 'random:'.$candidate : 'key:'.$key),
        ) as string;
        await \Lara\Writes::insert(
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
        $query = \Lara\Sql::raw(
            'SELECT id FROM lara_workflow_runs WHERE request_key = ',
        )
            ->then(\Lara\Sql::value($hash));
        if ($db is \Lara\Transaction && $db->dialect() === \Lara\Dialect::MYSQL)
            $query = $query->then(\Lara\Sql::raw(' FOR UPDATE'));
        $row = (await $db->execute($query))['rows'][0] ?? null;
        return ($row['id'] ?? null) as string;
    }

    public static async function find(
        \Lara\Executor $db,
        string $id,
        bool $lock = false,
    ): Awaitable<?\Lara\RawRow> {
        $select = \Lara\Sql::raw(
            'SELECT id, name, state, resume_at, last_error, updated_at, retry_count FROM lara_workflow_runs WHERE id = ',
        )->then(\Lara\Sql::value($id));
        if ($lock && $db->dialect() === \Lara\Dialect::MYSQL)
            $select = $select->then(\Lara\Sql::raw(' FOR UPDATE'));
        return (await $db->execute($select))['rows'][0] ?? null;
    }

    public static async function checkContext(
        \Lara\Executor $db,
        string $id,
        ?int $expectedRetry,
        ?\Lara\WorkflowLease $lease,
        bool $requireRun = true,
    ): Awaitable<?\Lara\RawRow> {
        $run = await self::find($db, $id, $db is \Lara\Transaction);
        if ($run is null) {
            if ($requireRun || $expectedRetry is nonnull || $lease is nonnull)
                throw new \Lara\HttpError(404, 'Workflow not found');
            return null;
        }
        if (
            ($run['state'] ?? null) === 'cancelled' ||
            (
                $expectedRetry is nonnull &&
                \Lara\Value::integer($run['retry_count'] ?? null) !==
                    $expectedRetry
            )
        ) throw new \Lara\WorkflowCancelled();
        if ($lease is nonnull) await $lease->check($db);
        return $run;
    }

    public static async function attributes(
        \Lara\Executor $db,
        string $id,
        dict<string, string> $values,
    ): Awaitable<void> {
        foreach ($values as $key => $value) {
            invariant(
                \HH\Lib\Regex\matches($key, re'/^[a-z0-9_.-]{1,80}$/D') &&
                    \HH\Lib\Str\length($value) <= 255,
                'Invalid workflow attribute',
            );
            await \Lara\Writes::insert(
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
        \Lara\Executor $db,
        string $id,
        string $payload,
        int $at,
        bool $purge,
        string $queueRoute,
        ?string $context = null,
    ): Awaitable<void> {
        await \Lara\Writes::insert($db, 'lara_workflow_inputs', vec[dict[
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
        ?\Lara\WorkflowLease $lease = null,
    ): Awaitable<?\Lara\WorkflowInput> {
        return await $db->transaction(
            async $tx ==> {
                $run = await self::find($tx, $id, true);
                if (
                    $run is null ||
                    (
                        $expectedRetry is nonnull &&
                        \Lara\Value::integer($run['retry_count'] ?? null) !==
                            $expectedRetry
                    ) ||
                    \HH\Lib\C\contains(
                        keyset['completed', 'cancelled', 'failed'],
                        ($run['state'] ?? null) as string,
                    )
                )
                    return null;
                $query = \Lara\Sql::raw(
                    'SELECT payload, active_delivery, run_context FROM lara_workflow_inputs WHERE run_id = ',
                )->then(\Lara\Sql::value($id));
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
            $db->dialect() === \Lara\Dialect::SQLITE,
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
        \Lara\Transaction $tx,
        ?\Lara\WorkflowLease $lease,
    ): Awaitable<void> {
        if ($lease is nonnull) await $lease->check($tx);
    }

    // Register the suspended waits under the same run lock as message delivery.
    // A value that arrived after the read but before this transaction is visible.
    public static async function suspend(
        \Illuminate\Database\Connection $db,
        string $id,
        \Lara\WorkflowSuspended $wait,
        ?int $expectedRetry,
        ?\Lara\WorkflowLease $lease = null,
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
                        \Lara\Value::integer($run['retry_count'] ?? null) !==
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
                    await \Lara\Writes::insert($tx, 'lara_workflow_waits', vec[
                        dict[
                            'run_id' => $id,
                            'wait_key' => $target['key'],
                            'kind' => $target['kind'],
                            'position_no' => $target['position'],
                            'name' => \base64_encode($target['name']),
                            'deadline' => $target['deadline'] ?? null,
                        ],
                    ]);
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
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    private static async function alreadyDelivered(
        \Lara\Transaction $tx,
        \Lara\WorkflowWait $target,
    ): Awaitable<bool> {
        $key = \Lara\Sql::value($target['key']);
        $until = $target['deadline'] ?? null;
        if ($target['kind'] === 'signal') {
            $query = \Lara\Sql::raw(
                'SELECT id FROM lara_checkpoints WHERE result IS NOT NULL AND id = ',
            )->then($key);
            if ($until is nonnull)
                $query = $query->then(\Lara\Sql::raw(
                    ' AND NOT EXISTS (SELECT 1 FROM lara_workflow_signal_times t WHERE t.id = lara_checkpoints.id AND t.received_at > ',
                ))
                    ->then(\Lara\Sql::value($until))
                    ->then(\Lara\Sql::raw(')'));
        } else {
            $query = \Lara\Sql::raw(
                'SELECT inbox_id FROM lara_workflow_messages WHERE inbox_id = ',
            )->then($key)
                ->then(\Lara\Sql::raw(' AND position_no = '))
                ->then(\Lara\Sql::value($target['position']));
            if ($until is nonnull)
                $query = $query->then(\Lara\Sql::raw(' AND received_at <= '))
                    ->then(\Lara\Sql::value($until));
        }
        return (await $tx->execute($query))['rows'] !== vec[];
    }

    public static async function requestWake(
        \Lara\Transaction $tx,
        string $id,
        string $kind,
        string $key,
        int $position,
        int $received,
    ): Awaitable<void> {
        $now = \Lara\Sql::value($received);
        await $tx->execute(
            \Lara\Sql::raw('UPDATE lara_workflow_waits SET ready_at = ')
                ->then($now)
                ->then(\Lara\Sql::raw(' WHERE ready_at IS NULL AND run_id = '))
                ->then(\Lara\Sql::value($id))
                ->then(\Lara\Sql::raw(' AND kind = '))
                ->then(\Lara\Sql::value($kind))
                ->then(\Lara\Sql::raw(' AND wait_key = '))
                ->then(\Lara\Sql::value($key))
                ->then(\Lara\Sql::raw(' AND position_no = '))
                ->then(\Lara\Sql::value($position))
                ->then(\Lara\Sql::raw(' AND (deadline IS NULL OR deadline >= '))
                ->then($now)
                ->then(\Lara\Sql::raw(')')),
        );
    }

    private static function routeMatch(
        string $queueRoute,
        bool $acceptLegacyRoute,
    ): \Lara\Sql {
        $route = \Lara\Sql::compare(
            'queue_route',
            \Lara\Comparison::EQ,
            $queueRoute,
        );
        if ($acceptLegacyRoute)
            return \Lara\Sql::anyOf(
                vec[$route, \Lara\Sql::raw('queue_route IS NULL')],
            );
        return $route;
    }

    public static async function wakeCandidates(
        \Lara\Executor $db,
        string $queueRoute,
        bool $acceptLegacyRoute,
        int $limit,
    ): Awaitable<vec<string>> {
        invariant($limit > 0 && $limit <= 1000, 'Invalid workflow wake limit');
        $ready = await $db->execute(
            \Lara\Sql::raw(
                'SELECT w.run_id FROM lara_workflow_waits w JOIN lara_workflow_runs r ON r.id = w.run_id JOIN lara_workflow_inputs i ON i.run_id = w.run_id WHERE w.ready_at IS NOT NULL AND i.payload IS NOT NULL AND r.state = ',
            )
                ->then(\Lara\Sql::value('waiting'))
                ->then(\Lara\Sql::raw(' AND '))
                ->then(
                    self::routeMatch($queueRoute, $acceptLegacyRoute)->parens(),
                )
                ->then(\Lara\Sql::raw(
                    ' GROUP BY w.run_id ORDER BY MIN(w.ready_at), w.run_id LIMIT ',
                ))
                ->then(\Lara\Sql::value($limit)),
        );
        return \HH\Lib\Vec\map(
            $ready['rows'],
            $row ==> ($row['run_id'] ?? null) as string,
        );
    }

    // The caller stages the wake delivery in the same transaction.
    public static async function takeWake(
        \Lara\Transaction $tx,
        string $id,
        string $queueRoute,
        bool $acceptLegacyRoute,
    ): Awaitable<?shape('name' => string, 'generation' => int)> {
        $run = await self::find($tx, $id, true);
        if (($run['state'] ?? null) !== 'waiting') return null;
        $match =
            \Lara\Sql::raw(' WHERE run_id = ')->then(\Lara\Sql::value($id));
        $ready = await $tx->execute(
            \Lara\Sql::raw('SELECT run_id FROM lara_workflow_waits')
                ->then($match)
                ->then(\Lara\Sql::raw(' AND ready_at IS NOT NULL LIMIT 1')),
        );
        if ($ready['rows'] === vec[]) return null;
        $input = await $tx->execute(
            \Lara\Sql::raw('SELECT run_id FROM lara_workflow_inputs')
                ->then($match)
                ->then(\Lara\Sql::raw(' AND payload IS NOT NULL AND '))
                ->then(
                    self::routeMatch($queueRoute, $acceptLegacyRoute)->parens(),
                ),
        );
        if ($input['rows'] === vec[]) return null;
        $now = \time();
        await self::clearWaits($tx, $id);
        await self::update($tx, $id, 'waiting', $now);
        await $tx->execute(
            \Lara\Sql::raw('UPDATE lara_workflow_inputs SET recover_at = ')
                ->then(\Lara\Sql::value($now))
                ->then($match),
        );
        return shape(
            'name' => ($run['name'] ?? null) as string,
            'generation' => \Lara\Value::integer($run['retry_count'] ?? null),
        );
    }

    private static async function clearWaits(
        \Lara\Transaction $tx,
        string $id,
    ): Awaitable<void> {
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_workflow_waits WHERE run_id = ')
                ->then(\Lara\Sql::value($id)),
        );
    }

    public static async function setWakeDelivery(
        \Lara\Transaction $tx,
        string $id,
        string $delivery,
    ): Awaitable<void> {
        await \Lara\Writes::insert($tx, 'lara_workflow_wake_deliveries', vec[
            dict[
                'id' => $delivery,
                'run_id' => $id,
            ],
        ]);
        await $tx->execute(
            \Lara\Sql::raw('UPDATE lara_workflow_inputs SET active_delivery = ')
                ->then(\Lara\Sql::value($delivery))
                ->then(\Lara\Sql::raw(' WHERE run_id = '))
                ->then(\Lara\Sql::value($id)),
        );
    }

    public static async function activeWake(
        \Lara\Executor $db,
        string $id,
    ): Awaitable<?string> {
        $row = (
            await $db->execute(
                \Lara\Sql::raw(
                    'SELECT active_delivery FROM lara_workflow_inputs WHERE run_id = ',
                )
                    ->then(\Lara\Sql::value($id)),
            )
        )['rows'][0] ??
            null;
        return ($row['active_delivery'] ?? null) as ?string;
    }

    public static async function prepareRetry(
        \Lara\Transaction $tx,
        string $id,
        string $queueRoute,
        bool $acceptLegacyRoute,
    ): Awaitable<?string> {
        $run = await self::find($tx, $id, true);
        if (($run['state'] ?? null) !== 'failed') return null;
        $match =
            \Lara\Sql::raw(' WHERE run_id = ')->then(\Lara\Sql::value($id));
        $route = self::routeMatch($queueRoute, $acceptLegacyRoute);
        $input = await $tx->execute(
            \Lara\Sql::raw('SELECT run_id FROM lara_workflow_inputs')
                ->then($match)
                ->then(\Lara\Sql::raw(' AND payload IS NOT NULL AND '))
                ->then($route->parens()),
        );
        if ($input['rows'] === vec[]) return null;
        $now = \time();
        await self::clearWaits($tx, $id);
        await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_workflow_steps SET generation = generation + 1, attempts = 0, status = ',
            )
                ->then(\Lara\Sql::value('pending'))
                ->then(\Lara\Sql::raw(', started_at = '))
                ->then(\Lara\Sql::value($now))
                ->then(\Lara\Sql::raw(', updated_at = '))
                ->then(\Lara\Sql::value($now))
                ->then(\Lara\Sql::raw(', resume_at = NULL, error = NULL'))
                ->then($match)
                ->then(\Lara\Sql::raw(' AND status = '))
                ->then(\Lara\Sql::value('failed')),
        );
        await $tx->execute(
            \Lara\Sql::raw('UPDATE lara_workflow_inputs SET recover_at = ')
                ->then(\Lara\Sql::value($now))
                ->then(
                    \Lara\Sql::raw(', result = NULL, active_delivery = NULL'),
                )
                ->then($match),
        );
        await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_workflow_runs SET retry_count = retry_count + 1, resume_at = NULL, last_error = NULL, state = ',
            )
                ->then(\Lara\Sql::value('queued'))
                ->then(\Lara\Sql::raw(', updated_at = '))
                ->then(\Lara\Sql::value($now))
                ->then(\Lara\Sql::raw(' WHERE id = '))
                ->then(\Lara\Sql::value($id)),
        );
        return ($run['name'] ?? null) as string;
    }

    public static async function stepState(
        \Lara\Executor $db,
        string $run,
        string $step,
    ): Awaitable<?\Lara\WorkflowStepState> {
        $query = \Lara\Sql::raw(
            'SELECT name, kind, generation, attempts, status, started_at, resume_at, error FROM lara_workflow_steps WHERE run_id = ',
        )->then(\Lara\Sql::value($run))
            ->then(\Lara\Sql::raw(' AND step_id = '))
            ->then(\Lara\Sql::value($step));
        $row = (await $db->execute($query))['rows'][0] ?? null;
        if ($row is null) return null;
        $resume = $row['resume_at'] ?? null;
        $error = $row['error'] ?? null;
        return shape(
            'name' => \base64_decode(($row['name'] ?? null) as string, true)
                as string,
            'kind' => ($row['kind'] ?? null) as string,
            'generation' => \Lara\Value::integer($row['generation'] ?? null),
            'attempts' => \Lara\Value::integer($row['attempts'] ?? null),
            'status' => ($row['status'] ?? null) as string,
            'started_at' => \Lara\Value::integer($row['started_at'] ?? null),
            'resume_at' =>
                $resume is null ? null : \Lara\Value::integer($resume),
            'error' => $error is null
                ? null
                : \base64_decode($error as string, true) as string,
        );
    }

    public static async function recordStep(
        \Lara\Transaction $tx,
        string $run,
        string $step,
        \Lara\WorkflowStepState $state,
    ): Awaitable<void> {
        $fields = \HH\Shapes::toDict($state);
        $fields['name'] = \base64_encode($state['name']);
        $error = $state['error'];
        if ($error is nonnull) $fields['error'] = \base64_encode($error);
        $fields['updated_at'] = \time();
        $row = $fields;
        $row['run_id'] = $run;
        $row['step_id'] = $step;
        await \Lara\Writes::insert(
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
        \Lara\WorkflowEvents $events,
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
        ?\Lara\WorkflowLease $lease = null,
        bool $split = false,
    ): Awaitable<?\Lara\WorkflowTransition> {
        return await $db->transaction(
            async $tx ==> {
                $run = await self::find($tx, $id, true);
                if ($run is null) return null;
                $match = \Lara\Sql::raw(' WHERE run_id = ')->then(
                    \Lara\Sql::value($id),
                );
                $row = (
                    await $tx->execute(
                        \Lara\Sql::raw(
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
                    \Lara\Value::integer($row['purge_on_finish'] ?? 0) === 1;
                if (
                    \HH\Lib\C\contains(
                        keyset['completed', 'failed', 'cancelled'],
                        $state,
                    )
                ) {
                    if ($split)
                        await \Lara\WorkflowDispatches::forgetRun($tx, $id);
                    await \Lara\WorkflowStarts::release($tx, $id);
                    await \Lara\WorkflowTokens::release(
                        $tx,
                        $id,
                        $state !== 'failed' || $purge,
                    );
                }
                $value = ($row['payload'] ?? null) as ?string;
                $terminal = shape(
                    'run' => new \Lara\WorkflowRunInfo(
                        $id,
                        ($run['name'] ?? null) as string,
                        \Lara\Value::integer($run['retry_count'] ?? 0),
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
                        \Lara\Sql::raw(
                            'UPDATE lara_workflow_inputs SET payload = NULL, result = NULL, run_context = NULL',
                        )->then($match),
                    );
                } else if ($row is nonnull && $output is nonnull) {
                    await $tx->execute(
                        \Lara\Sql::raw(
                            'UPDATE lara_workflow_inputs SET result = ',
                        )
                            ->then(\Lara\Sql::value(\base64_encode($output)))
                            ->then($match),
                    );
                }
                return $terminal;
            },
            1,
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public static async function recordRetry(
        \Illuminate\Database\Connection $db,
        string $id,
        int $generation,
        string $error,
        \Lara\WorkflowLease $lease,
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
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public static async function show(
        \Lara\Executor $db,
        string $id,
    ): Awaitable<?\Lara\RawRow> {
        $run = await self::find($db, $id);
        if ($run is null) return null;
        $rows = await $db->execute(
            \Lara\Sql::raw(
                'SELECT label, contents FROM lara_workflow_attributes WHERE run_id = ',
            )->then(\Lara\Sql::value($id))
                ->then(\Lara\Sql::raw(' ORDER BY label')),
        );
        $attributes = dict[];
        foreach ($rows['rows'] as $row)
            $attributes[($row['label'] ?? null) as string] = (
                $row['contents'] ?? null
            ) as string;
        $run['attributes'] = $attributes;
        $data = (
            await $db->execute(
                \Lara\Sql::raw(
                    'SELECT payload, result FROM lara_workflow_inputs WHERE run_id = ',
                )
                    ->then(\Lara\Sql::value($id)),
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
                \Lara\Sql::raw(
                    'SELECT name, kind, generation, attempts, status, started_at, updated_at, resume_at, error FROM lara_workflow_steps WHERE run_id = ',
                )
                    ->then(\Lara\Sql::value($id))
                    ->then(\Lara\Sql::raw(' ORDER BY started_at, step_id')),
            )
        )['rows'];
        $run['steps'] = \HH\Lib\Vec\map($steps, $step ==> {
            foreach (
                vec['generation', 'attempts', 'started_at', 'updated_at'] as
                    $field
            )
                $step[$field] = \Lara\Value::integer($step[$field] ?? null);
            $resume = $step['resume_at'] ?? null;
            if ($resume is nonnull)
                $step['resume_at'] = \Lara\Value::integer($resume);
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
            \Lara\Sql::raw(
                'SELECT name, kind, position_no, deadline, ready_at FROM lara_workflow_waits WHERE run_id = ',
            )
                ->then(\Lara\Sql::value($id))
                ->then(\Lara\Sql::raw(' ORDER BY kind, wait_key, position_no')),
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
                    $wait[$field] = \Lara\Value::integer($value);
            }
            return $wait;
        });
        return $run;
    }

    public static async function owns(
        \Lara\Executor $db,
        string $id,
        string $kind,
        string $key,
    ): Awaitable<void> {
        await \Lara\Writes::insert(
            $db,
            'lara_workflow_data',
            vec[dict['run_id' => $id, 'kind' => $kind, 'data_key' => $key]],
            dict['data_key' => $key],
        );
    }

    public static async function retired(
        \Lara\Executor $db,
        string $id,
    ): Awaitable<bool> {
        $row = await $db->execute(
            \Lara\Sql::raw('SELECT id FROM lara_retired_workflows WHERE id = ')
                ->then(\Lara\Sql::value($id)),
        );
        return $row['rows'] !== vec[];
    }

    private static async function clearData(
        \Lara\Transaction $tx,
        string $id,
    ): Awaitable<void> {
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_workflow_steps WHERE run_id = ')
                ->then(\Lara\Sql::value($id)),
        );
        $keys = \Lara\Sql::raw(
            ' IN (SELECT data_key FROM lara_workflow_data WHERE run_id = ',
        )->then(\Lara\Sql::value($id))
            ->then(\Lara\Sql::raw(' AND kind = '));
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_checkpoints WHERE id')->then($keys)
                ->then(\Lara\Sql::value('checkpoint'))
                ->then(\Lara\Sql::raw(')')),
        );
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_workflow_messages WHERE inbox_id')
                ->then($keys)
                ->then(\Lara\Sql::value('inbox'))
                ->then(\Lara\Sql::raw(')')),
        );
    }

    public static async function prune(
        \Illuminate\Database\Connection $db,
        int $before,
        bool $split = false,
    ): Awaitable<int> {
        invariant($before <= \time(), 'Cutoff cannot be in the future');
        $done =
            \Lara\Sql::inList('state', vec['completed', 'cancelled', 'failed'])
                ->then(\Lara\Sql::raw(' AND updated_at <= '))
                ->then(\Lara\Sql::value($before));
        $count = 0;
        do {
            $candidates = await $db->execute(
                \Lara\Sql::raw('SELECT id FROM lara_workflow_runs WHERE ')
                    ->then($done)
                    ->then(\Lara\Sql::raw(' ORDER BY updated_at,id LIMIT 100')),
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
                            \Lara\Value::integer($run['updated_at'] ?? null) >
                                $before
                        ) return 0;
                        $match = \Lara\Sql::raw(' WHERE id = ')->then(
                            \Lara\Sql::value($id),
                        );
                        await self::clearWaits($tx, $id);
                        await \Lara\WorkflowStarts::release($tx, $id);
                        await \Lara\WorkflowTokens::release($tx, $id, true);
                        await self::clearData($tx, $id);
                        if ($split)
                            await \Lara\WorkflowDispatches::forgetRun($tx, $id);
                        else await self::pruneDeliveries($tx, $id, $match);
                        await \Lara\Writes::insert(
                            $tx,
                            'lara_retired_workflows',
                            vec[dict['id' => $id]],
                        );
                        await $tx->execute(
                            \Lara\Sql::raw(
                                'DELETE FROM lara_workflow_attributes WHERE run_id = ',
                            )
                                ->then(\Lara\Sql::value($id)),
                        );
                        await $tx->execute(
                            \Lara\Sql::raw(
                                'DELETE FROM lara_workflow_data WHERE run_id = ',
                            )
                                ->then(\Lara\Sql::value($id)),
                        );
                        await $tx->execute(
                            \Lara\Sql::raw('DELETE FROM lara_workflow_runs')
                                ->then($match),
                        );
                        return 1;
                    },
                    1,
                    $db->dialect() === \Lara\Dialect::SQLITE,
                );
            }
        } while (\HH\Lib\C\count($candidates['rows']) === 100);
        return $count;
    }

    private static async function pruneDeliveries(
        \Lara\Transaction $tx,
        string $id,
        \Lara\Sql $match,
    ): Awaitable<void> {
        $deliveries = $match
            ->then(\Lara\Sql::raw(
                ' OR id IN (SELECT id FROM lara_workflow_deliveries WHERE run_id = ',
            ))
            ->then(\Lara\Sql::value($id))
            ->then(\Lara\Sql::raw(
                ') OR id IN (SELECT id FROM lara_workflow_wake_deliveries WHERE run_id = ',
            ))
            ->then(\Lara\Sql::value($id))
            ->then(\Lara\Sql::raw(')'));
        foreach (
            vec['lara_jobs', 'lara_queue_outbox', 'lara_sqs_jobs'] as $table
        )
            await $tx->execute(
                \Lara\Sql::raw('DELETE FROM ')
                    ->then(\Lara\Sql::identifier($table))
                    ->then($deliveries),
            );
    }

    public static async function recent(
        \Lara\Executor $db,
        int $limit = 100,
        dict<string, string> $matching = dict[],
        ?string $state = null,
        ?string $name = null,
    ): Awaitable<vec<\Lara\RawRow>> {
        invariant($limit > 0 && $limit <= 1000, 'Invalid workflow list limit');
        $sql = \Lara\Sql::raw(
            'SELECT id, name, state, resume_at, last_error, updated_at FROM lara_workflow_runs',
        );
        $conditions = vec[];
        if ($state is nonnull)
            $conditions[] =
                \Lara\Sql::compare('state', \Lara\Comparison::EQ, $state);
        if ($name is nonnull)
            $conditions[] =
                \Lara\Sql::compare('name', \Lara\Comparison::EQ, $name);
        foreach ($matching as $key => $value)
            $conditions[] = \Lara\Sql::raw(
                'id IN (SELECT run_id FROM lara_workflow_attributes WHERE label = ',
            )->then(\Lara\Sql::value($key))
                ->then(\Lara\Sql::raw(' AND contents = '))
                ->then(\Lara\Sql::value($value))
                ->then(\Lara\Sql::raw(')'));
        if ($conditions !== vec[])
            $sql = $sql->then(\Lara\Sql::raw(' WHERE '))
                ->then(\Lara\Sql::allOf($conditions));
        return (
            await $db->execute(
                $sql->then(
                    \Lara\Sql::raw(' ORDER BY updated_at DESC, id DESC LIMIT '),
                )
                    ->then(\Lara\Sql::value($limit)),
            )
        )['rows'];
    }

    public static async function update(
        \Lara\Executor $db,
        string $id,
        string $state,
        ?int $resumeAt = null,
        ?string $error = null,
        ?int $expectedRetry = null,
    ): Awaitable<bool> {
        $sql = \Lara\Sql::raw('UPDATE lara_workflow_runs SET state = ')
            ->then(\Lara\Sql::value($state))
            ->then(\Lara\Sql::raw(', resume_at = '))
            ->then(\Lara\Sql::value($resumeAt))
            ->then(\Lara\Sql::raw(', last_error = '))
            ->then(\Lara\Sql::value($error))
            ->then(\Lara\Sql::raw(', updated_at = '))
            ->then(\Lara\Sql::value(\time()))
            ->then(\Lara\Sql::raw(' WHERE id = '))
            ->then(\Lara\Sql::value($id))
            ->then(\Lara\Sql::raw(' AND state NOT IN ('))
            ->then(\Lara\Sql::value('completed'))
            ->then(\Lara\Sql::raw(', '))
            ->then(\Lara\Sql::value('cancelled'))
            ->then(\Lara\Sql::raw(', '))
            ->then(\Lara\Sql::value('failed'))
            ->then(\Lara\Sql::raw(')'));
        if ($expectedRetry is nonnull)
            $sql = $sql->then(\Lara\Sql::raw(' AND retry_count = '))
                ->then(\Lara\Sql::value($expectedRetry));
        $result = await $db->execute($sql);
        return $result['affected'] === 1;
    }
}
