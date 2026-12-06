namespace Lara;

use namespace HH\Lib\{C, SecureRandom, Str, Vec};
enum JobGroupMode: string as string {
    CHAIN = 'chain';
    BATCH = 'batch';
}
type GroupEntry = shape(
    'name' => string,
    'payload' => string,
    ?'connection' => string,
    ?'queue' => string,
);
type JobGroupOptions = shape(
    ?'allow_failures' => bool,
    ?'catch' => vec<\Lara\GroupEntry>,
    ?'finally' => vec<\Lara\GroupEntry>,
    ?'connection' => string,
    ?'queue' => string,
);
type GroupRoute = shape(
    'connection' => string,
    'queue' => string,
    'fingerprint' => string,
);
type RoutedGroupEntry =
    shape('entry' => \Lara\GroupEntry, 'target' => \Lara\JobQueue);
type GroupDefaults = shape('route' => \Lara\GroupRoute, 'explicit' => bool);
type GroupGrowth =
    shape('defaults' => \Lara\GroupDefaults, 'origin' => \Lara\GroupRoute);
type GroupPlacement = shape(
    'root' => string,
    'parent' => ?string,
    'slot' => ?int,
    'batch' => ?string,
);
enum GroupOutcome: string as string {
    SUCCEEDED = 'succeeded';
    FAILED = 'failed';
    SKIPPED = 'skipped';
    CANCELLED = 'cancelled';
}
type GroupProgress = shape(
    'mode' => string,
    'total' => int,
    'completed' => int,
    'errors' => int,
    'failed' => int,
    'finished' => bool,
    'cancelled' => bool,
);
type GroupFailure = shape(
    'position' => int,
    'name' => string,
    'exception' => string,
    ?'group_id' => string,
    ?'child_group_id' => string,
);
type GroupChild =
    shape('id' => string, 'position' => int, 'mode' => \Lara\JobGroupMode);
type GroupMember = shape(
    'name' => string,
    'payload' => string,
    'initial_delivery' => ?string,
    'generation' => int,
    'batch_id' => ?string,
    'chain_id' => ?string,
    'graph_callback' => bool,
);

final class JobGroups {
    use JobGroupGraphCallbacks;

    public function __construct(
        private \Illuminate\Database\Connection $db,
        private \Lara\JobQueue $jobs,
        private bool $discard,
        private ?string $retryRoute = null,
    ) {}

    public async function dispatch(
        \Lara\JobGroupMode $mode,
        vec<\Lara\GroupEntry> $entries,
        ?\Lara\GroupEntry $onComplete = null,
        ?\Lara\Transaction $tx = null,
        \Lara\JobGroupOptions $options = shape(),
    ): Awaitable<string> {
        invariant(!C\is_empty($entries), 'A group needs at least one job');
        $allowFailures = $options['allow_failures'] ?? false;
        invariant(
            !$allowFailures || $mode === \Lara\JobGroupMode::BATCH,
            'Only batches can allow failures',
        );
        $defaults = $this->groupDefaults($options, $this->originDefaults());
        $members = $this->routeEntries(
            $entries,
            $defaults['route'],
            $defaults['explicit'],
        );
        $id = SecureRandom\string(48, '0123456789abcdef');
        $stage = async (\Lara\Transaction $scope) ==> {
            if (
                $this->jobs
                    ->interceptGroup(
                        $scope,
                        $id,
                        $mode,
                        $entries,
                        $onComplete,
                        $options,
                    )
            )
                return;
            await $this->insertGroup(
                $scope,
                $id,
                $mode,
                $onComplete,
                $options,
                $defaults,
            );
            await $this->insertItems($scope, $id, $mode, 0, $members);
        };
        if ($tx is nonnull) await $stage($tx);
        else
            await $this->db
                ->transaction(
                    $stage,
                    1,
                    $this->db->dialect() === \Lara\Dialect::SQLITE,
                );
        return $id;
    }

    public async function dispatchPlan(
        \Lara\JobGroupPlan $plan,
        ?\Lara\Transaction $tx = null,
    ): Awaitable<string> {
        $plan = \Lara\JobGroupGraph::normalize($plan);
        $root = SecureRandom\string(48, '0123456789abcdef');
        $stage = async (\Lara\Transaction $scope) ==> {
            if ($this->jobs->interceptPlan($scope, $root, $plan)) return;
            await $this->insertPlan(
                $scope,
                $root,
                $plan,
                shape(
                    'root' => $root,
                    'parent' => null,
                    'slot' => null,
                    'batch' => null,
                ),
                $this->originDefaults(),
                self::route($this->jobs),
            );
            if (!$this->discard) await $this->activateGraphGroup($scope, $root);
        };
        if ($tx is nonnull) await $tx->savepoint($stage);
        else
            await $this->db
                ->transaction(
                    $stage,
                    1,
                    $this->db->dialect() === \Lara\Dialect::SQLITE,
                );
        return $root;
    }

    private function originDefaults(): \Lara\GroupDefaults {
        return shape('route' => self::route($this->jobs), 'explicit' => false);
    }

    private function groupDefaults(
        \Lara\JobGroupOptions $options,
        \Lara\GroupDefaults $inherited,
    ): \Lara\GroupDefaults {
        $route = $inherited['route'];
        $connection = $options['connection'] ?? $route['connection'];
        $same = $connection === $route['connection'];
        $lane = $options['queue'] ?? null;
        return shape(
            'route' => self::route(
                $this->jobs->forGroupRoute(
                    $connection,
                    $lane ?? ($same ? $route['queue'] : null),
                ),
            ),
            'explicit' => $lane is nonnull || ($same && $inherited['explicit']),
        );
    }

    private async function insertGroup(
        \Lara\Transaction $tx,
        string $id,
        \Lara\JobGroupMode $mode,
        ?\Lara\GroupEntry $completion,
        \Lara\JobGroupOptions $options,
        \Lara\GroupDefaults $defaults,
        ?\Lara\GroupPlacement $placement = null,
        ?\Lara\GroupRoute $callbackOrigin = null,
    ): Awaitable<void> {
        $origin = $callbackOrigin ?? self::route($this->jobs);
        $completionTarget = $completion is null
            ? null
            : $this->routeEntry($completion, $origin, true, false)['target'];
        $catch = $this->routeEntries(
            $options['catch'] ?? vec[],
            $origin,
            true,
            false,
        );
        $finally = $this->routeEntries(
            $options['finally'] ?? vec[],
            $origin,
            true,
            false,
        );
        $row = dict[
            'id' => $id,
            'mode' => $mode,
            'cancelled' => (int)$this->discard,
            'allow_failures' => (int)($options['allow_failures'] ?? false),
            'queue_route' =>
                $this->retryRoute is null ? null : $origin['fingerprint'],
            'origin_target' => self::encodeRoute($origin),
            'member_target' => self::encodeRoute($defaults['route']),
            'member_queue_explicit' => (int)$defaults['explicit'],
        ];
        if ($placement is nonnull) {
            $row['graph_root'] = $placement['root'];
            $row['graph_parent'] = $placement['parent'];
            $row['graph_slot'] = $placement['slot'];
            $row['graph_batch'] = $mode === \Lara\JobGroupMode::CHAIN
                ? $placement['batch']
                : null;
            $row['graph_active'] = 0;
        }
        await \Lara\Writes::insert($tx, 'lara_job_groups', vec[$row]);
        await \Lara\Writes::insert($tx, 'lara_job_group_history', vec[dict[
            'id' => $id,
            'touched' => \time(),
            'finished' => 0,
            'completion_job' => $completion['name'] ?? null,
            'completion_payload' => $completion is null
                ? null
                : \base64_encode($completion['payload']),
            'completion_target' => $completionTarget is null
                ? null
                : self::encodeRoute(self::route($completionTarget)),
            'failure_callbacks' => self::encodeCallbacks($catch),
            'final_callbacks' => self::encodeCallbacks($finally),
        ]]);
    }

    private async function insertPlan(
        \Lara\Transaction $tx,
        string $id,
        \Lara\JobGroupPlan $plan,
        \Lara\GroupPlacement $placement,
        \Lara\GroupDefaults $inherited,
        \Lara\GroupRoute $origin,
    ): Awaitable<void> {
        $defaults = $this->groupDefaults($plan->options, $inherited);
        await $this->insertGroup(
            $tx,
            $id,
            $plan->mode,
            $plan->onComplete,
            $plan->options,
            $defaults,
            $placement,
            $origin,
        );
        $nearestBatch = $plan->mode === \Lara\JobGroupMode::BATCH
            ? $id
            : $placement['batch'];
        foreach ($plan->steps as $position => $step)
            await $this->insertPlannedStep(
                $tx,
                shape(
                    'root' => $placement['root'],
                    'parent' => $id,
                    'slot' => $position,
                    'batch' => $nearestBatch,
                ),
                $step,
                null,
                $defaults,
                $origin,
                false,
            );
    }

    private async function insertPlannedStep(
        \Lara\Transaction $tx,
        \Lara\GroupPlacement $placement,
        \Lara\GroupStep $step,
        ?int $order,
        \Lara\GroupDefaults $defaults,
        \Lara\GroupRoute $origin,
        bool $activate,
    ): Awaitable<void> {
        $id = $placement['parent'];
        $position = $placement['slot'];
        invariant(
            $id is nonnull && $position is nonnull,
            'Expected a job group position',
        );
        $entry = $step['job'] ?? null;
        if ($entry is nonnull) {
            $routed = $this->routeEntry(
                $entry,
                $defaults['route'],
                $defaults['explicit'],
                true,
            );
            await $this->insertItem($tx, $id, $position, $routed, $order);
            if ($activate)
                await $this->stageItem($tx, $id, $position, $routed['target']);
            return;
        }
        $child = SecureRandom\string(48, '0123456789abcdef');
        await \Lara\Writes::insert($tx, 'lara_job_items', vec[dict[
            'group_id' => $id,
            'position_no' => $position,
            'chain_order' => $order,
            'name' => \Lara\JobQueue::GROUP_JOB,
            'payload' => '',
            'completed' => 0,
            'has_error' => 0,
            'active_delivery' => '',
            'child_group_id' => $child,
        ]]);
        await $this->insertPlan(
            $tx,
            $child,
            ($step['group'] ?? null) as \Lara\JobGroupPlan,
            $placement,
            $defaults,
            $origin,
        );
        if ($activate) await $this->activateGraphGroup($tx, $child);
    }

    private static function route(\Lara\JobQueue $queue): \Lara\GroupRoute {
        return shape(
            'connection' => $queue->groupConnection(),
            'queue' => $queue->groupLane(),
            'fingerprint' => $queue->groupRoute(),
        );
    }

    private static function encodeRoute(\Lara\GroupRoute $route): string {
        return \json_encode($route) as string;
    }

    protected static function decodeRoute(mixed $value): \Lara\GroupRoute {
        $parts = $value as dict<_, _>;
        return shape(
            'connection' => ($parts['connection'] ?? null) as string,
            'queue' => ($parts['queue'] ?? null) as string,
            'fingerprint' => ($parts['fingerprint'] ?? null) as string,
        );
    }

    protected static function storedRoute(mixed $value): ?\Lara\GroupRoute {
        return $value is null
            ? null
            : self::decodeRoute(
                \json_decode($value as string, true, 512, \JSON_FB_HACK_ARRAYS),
            );
    }

    protected function openRoute(?\Lara\GroupRoute $route): \Lara\JobQueue {
        if ($route is null) return $this->jobs;
        $target =
            $this->jobs->forGroupRoute($route['connection'], $route['queue']);
        invariant(
            self::route($target) === $route,
            'The configured queue route changed after group dispatch',
        );
        return $target;
    }

    private function routeEntry(
        \Lara\GroupEntry $entry,
        \Lara\GroupRoute $defaults,
        bool $explicitQueue,
        bool $useJobLane,
    ): \Lara\RoutedGroupEntry {
        $connection = $entry['connection'] ?? $defaults['connection'];
        $inherits = $connection === $defaults['connection'];
        $lane = $entry['queue'] ??
            ($inherits && $explicitQueue ? $defaults['queue'] : null);
        if ($lane is null && $useJobLane)
            $lane =
                $this->jobs->groupJobLane($entry['name'], $entry['payload']);
        $target = $this->jobs->forGroupRoute(
            $connection,
            $lane ?? ($inherits ? $defaults['queue'] : null),
        );
        if ($inherits && $target->groupLane() === $defaults['queue'])
            invariant(
                $target->groupRoute() === $defaults['fingerprint'],
                'The configured queue route changed after group dispatch',
            );
        invariant(
            $entry['name'] !== \Lara\JobQueue::GROUP_JOB &&
                $target->registered($entry['name']),
            'Unknown group job %s on %s:%s',
            $entry['name'],
            $target->groupConnection(),
            $target->groupLane(),
        );
        invariant(
            !$target->requiresDirectWorkflowDispatch($entry['name']),
            'Dispatch non-SQL workflows directly',
        );
        return shape('entry' => $entry, 'target' => $target);
    }

    private function routeEntries(
        vec<\Lara\GroupEntry> $entries,
        \Lara\GroupRoute $defaults,
        bool $explicitQueue,
        bool $useJobLane = true,
    ): vec<\Lara\RoutedGroupEntry> {
        return Vec\map(
            $entries,
            $entry ==> $this->routeEntry(
                $entry,
                $defaults,
                $explicitQueue,
                $useJobLane,
            ),
        );
    }

    private static function encodeCallbacks(
        vec<\Lara\RoutedGroupEntry> $entries,
    ): ?string {
        if ($entries === vec[]) return null;
        return \json_encode(Vec\map(
            $entries,
            $routed ==> vec[
                $routed['entry']['name'],
                \base64_encode($routed['entry']['payload']),
                self::route($routed['target']),
            ],
        )) as string;
    }

    protected static function decodeCallbacks(string $encoded): vec<mixed> {
        return \json_decode($encoded, true, 512, \JSON_FB_HACK_ARRAYS)
            as vec<_>;
    }

    private async function stageCallbacks(
        \Lara\Transaction $tx,
        mixed $encoded,
        \Lara\RawRow $group,
    ): Awaitable<void> {
        if ($encoded is null) return;
        foreach (self::decodeCallbacks($encoded as string) as $entry) {
            $parts = $entry as vec<_>;
            $route = $parts[2] ?? null;
            $target = $this->openRoute(
                $route is null
                    ? self::storedRoute($group['origin_target'] ?? null)
                    : self::decodeRoute($route),
            );
            await $target->enqueue(
                $tx,
                $parts[0] as string,
                \base64_decode($parts[1] as string, true) as string,
                0,
            );
        }
    }

    private static function delivery(string $encoded): (string, int, int) {
        $parts = Str\split($encoded, ':', 3);
        return tuple(
            $parts[0],
            \Lara\Value::integer($parts[1] ?? null),
            \Lara\Value::integer($parts[2] ?? 0),
        );
    }

    protected static function itemMatch(
        string $id,
        int $position,
        int $generation,
        ?string $physical = null,
    ): \Lara\Sql {
        $match = \Lara\Sql::raw(' WHERE group_id = ')
            ->then(\Lara\Sql::value($id))
            ->then(\Lara\Sql::raw(' AND position_no = '))
            ->then(\Lara\Sql::value($position))
            ->then(\Lara\Sql::raw(' AND generation = '))
            ->then(\Lara\Sql::value($generation));
        if ($physical is null) return $match;
        // Older rows have only the initial physical ID. Their retried generations
        // did not record the delivery ID, so generation still fences those rows.
        return $match
            ->then(\Lara\Sql::raw(
                ' AND COALESCE(active_delivery, CASE WHEN generation = 0 THEN initial_delivery END, ',
            ))
            ->then(\Lara\Sql::value($physical))
            ->then(\Lara\Sql::raw(') = '))
            ->then(\Lara\Sql::value($physical));
    }

    private static function groupId(string $id): \Lara\Sql {
        return \Lara\Sql::raw(' WHERE id = ')->then(\Lara\Sql::value($id));
    }

    protected function exactDeliveryRoute(): \Lara\Sql {
        return \Lara\Sql::raw('delivery_route = ')
            ->then(\Lara\Sql::value($this->jobs->groupRoute()))
            ->then(\Lara\Sql::raw(' AND delivery_connection = '))
            ->then(\Lara\Sql::value($this->jobs->groupConnection()))
            ->then(\Lara\Sql::raw(' AND delivery_queue = '))
            ->then(\Lara\Sql::value($this->jobs->groupLane()));
    }

    private function memberRoute(\Lara\Sql $legacy): \Lara\Sql {
        $route = \Lara\Sql::value($this->jobs->groupRoute());
        return \Lara\Sql::raw(' AND ((')->then($this->exactDeliveryRoute())
            ->then(\Lara\Sql::raw(') OR (delivery_route IS NULL AND COALESCE('))
            ->then($legacy)
            ->then(\Lara\Sql::raw(', '))
            ->then($route)
            ->then(\Lara\Sql::raw(') = '))
            ->then($route)
            ->then(\Lara\Sql::raw('))'));
    }

    protected function memberTarget(\Lara\RawRow $item): \Lara\JobQueue {
        $fingerprint = ($item['delivery_route'] ?? null) as ?string;
        if ($fingerprint is null) return $this->jobs;
        return $this->openRoute(shape(
            'connection' => ($item['delivery_connection'] ?? null) as string,
            'queue' => ($item['delivery_queue'] ?? null) as string,
            'fingerprint' => $fingerprint,
        ));
    }

    protected async function stageItem(
        \Lara\Transaction $tx,
        string $id,
        int $position,
        \Lara\JobQueue $target,
        int $generation = 0,
    ): Awaitable<void> {
        $payload = $id.':'.(string)$position;
        if ($generation > 0) $payload .= ':'.(string)$generation;
        $delivery =
            await $target->enqueue($tx, \Lara\JobQueue::GROUP_JOB, $payload, 0);
        $update = \Lara\Sql::raw('UPDATE lara_job_items SET active_delivery = ')
            ->then(\Lara\Sql::value($delivery));
        if ($generation === 0)
            $update = $update->then(\Lara\Sql::raw(', initial_delivery = '))
                ->then(\Lara\Sql::value($delivery));
        await $tx->execute(
            $update->then(self::itemMatch($id, $position, $generation)),
        );
    }

    private async function insertItems(
        \Lara\Transaction $tx,
        string $id,
        \Lara\JobGroupMode $mode,
        int $start,
        vec<\Lara\RoutedGroupEntry> $entries,
    ): Awaitable<void> {
        foreach ($entries as $i => $routed) {
            $position = $start + $i;
            await $this->insertItem($tx, $id, $position, $routed);
            if ($mode === \Lara\JobGroupMode::BATCH || $position === 0)
                await $this->stageItem($tx, $id, $position, $routed['target']);
        }
    }

    private async function insertItem(
        \Lara\Transaction $tx,
        string $id,
        int $position,
        \Lara\RoutedGroupEntry $routed,
        ?int $order = null,
    ): Awaitable<void> {
        $entry = $routed['entry'];
        $target = $routed['target'];
        await \Lara\Writes::insert($tx, 'lara_job_items', vec[dict[
            'group_id' => $id,
            'position_no' => $position,
            'chain_order' => $order,
            'name' => $entry['name'],
            'payload' => \base64_encode($entry['payload']),
            'completed' => 0,
            'has_error' => 0,
            // Keep an unstaged chain tail distinct from a pre-migration member.
            'active_delivery' => '',
            'delivery_connection' => $target->groupConnection(),
            'delivery_queue' => $target->groupLane(),
            'delivery_route' => $target->groupRoute(),
        ]]);
    }

    private async function activateGraphGroup(
        \Lara\Transaction $tx,
        string $id,
    ): Awaitable<void> {
        $nowActive = await $tx->execute(
            \Lara\Sql::raw('UPDATE lara_job_groups SET graph_active = 1')
                ->then(self::groupId($id))
                ->then(
                    \Lara\Sql::raw(' AND graph_active = 0 AND cancelled = 0'),
                ),
        );
        if ($nowActive['affected'] !== 1) return;
        $group = await self::lockGroup($tx, $id);
        invariant($group is nonnull, 'Activated job group disappeared');
        $mode = \Lara\JobGroupMode::assert(($group['mode'] ?? null) as string);
        if ($mode === \Lara\JobGroupMode::CHAIN) {
            await $this->advanceGroup($tx, $id, $mode, $group);
            return;
        }
        $items = await $tx->execute(\Lara\JobGroupGraph::current(
            $tx,
            \Lara\Sql::raw('SELECT * FROM lara_job_items WHERE group_id = ')
                ->then(\Lara\Sql::value($id))
                ->then(\Lara\Sql::raw(' ORDER BY position_no')),
        ));
        if ($items['rows'] === vec[]) {
            await $this->advanceGroup($tx, $id, $mode, $group);
            return;
        }
        foreach ($items['rows'] as $row)
            await $this->stagePlannedItem($tx, $id, $row);
    }

    private async function stagePlannedItem(
        \Lara\Transaction $tx,
        string $id,
        \Lara\RawRow $row,
    ): Awaitable<void> {
        $child = $row['child_group_id'] ?? null;
        if ($child is string) {
            await $this->activateGraphGroup($tx, $child);
            return;
        }
        if (($row['active_delivery'] ?? '') !== '') return;
        await $this->stageItem(
            $tx,
            $id,
            \Lara\Value::integer($row['position_no'] ?? null),
            $this->memberTarget($row),
            \Lara\Value::integer($row['generation'] ?? null),
        );
    }

    private static async function lockGroup(
        \Lara\Transaction $tx,
        string $id,
    ): Awaitable<?\Lara\RawRow> {
        $root = await \Lara\JobGroupGraph::lockRoot($tx, $id);
        $select = \Lara\Sql::raw(
            'SELECT g.*, h.finished, h.graph_outcome FROM lara_job_groups g LEFT JOIN lara_job_group_history h ON h.id = g.id WHERE g.id = ',
        )->then(\Lara\Sql::value($id));
        if ($tx->dialect() === \Lara\Dialect::MYSQL)
            $select = $select->then(\Lara\Sql::raw(' FOR UPDATE'));
        $row = (await $tx->execute($select))['rows'][0] ?? null;
        invariant(
            ($row['graph_root'] ?? null) === $root ||
                ($root is null && ($row['graph_root'] ?? null) === $id) ||
                $row is null,
            'Job group graph root is unavailable',
        );
        return $row;
    }

    private static function closed(\Lara\RawRow $row): bool {
        return
            self::finished($row) || ($row['graph_outcome'] ?? null) is nonnull;
    }

    private static function finished(\Lara\RawRow $row): bool {
        return \Lara\Value::integer($row['cancelled'] ?? null) !== 0 ||
            \Lara\Value::integer($row['finished'] ?? 0) !== 0;
    }

    private static async function history(
        \Lara\Transaction $tx,
        string $id,
    ): Awaitable<\Lara\RawRow> {
        return (
            await $tx->execute(\Lara\JobGroupGraph::current(
                $tx,
                \Lara\Sql::raw(
                    'SELECT completion_job, completion_payload, completion_target, caught, failure_callbacks, final_callbacks, graph_outcome FROM lara_job_group_history',
                )->then(self::groupId($id)),
            ))
        )['rows'][0] ??
            dict[];
    }

    private static async function itemCounts(
        \Lara\Transaction $tx,
        string $id,
    ): Awaitable<(int, int)> {
        $row = (
            await $tx->execute(\Lara\JobGroupGraph::current(
                $tx,
                \Lara\Sql::raw(
                    'SELECT COUNT(*) AS total, SUM(completed) AS done FROM lara_job_items WHERE group_id = ',
                )
                    ->then(\Lara\Sql::value($id))
                    ->then(\Lara\Sql::raw(' AND graph_callback IS NULL')),
            ))
        )['rows'][0];
        return tuple(
            \Lara\Value::integer($row['total'] ?? 0),
            \Lara\Value::integer($row['done'] ?? 0),
        );
    }

    public async function append(
        string $id,
        vec<\Lara\GroupEntry> $entries,
    ): Awaitable<void> {
        await $this->appendSteps(
            $id,
            Vec\map($entries, $entry ==> shape('job' => $entry)),
        );
    }

    public async function appendSteps(
        string $id,
        vec<\Lara\GroupStep> $steps,
        ?\Lara\Transaction $tx = null,
    ): Awaitable<void> {
        $stage = async (\Lara\Transaction $scope) ==> {
            $group = await self::lockGroup($scope, $id);
            invariant(
                $group is nonnull && !self::closed($group),
                'Group is closed',
            );
            $route = $group['queue_route'] ?? null;
            invariant(
                ($route is null || $route === $this->retryRoute) &&
                    $this->controlsOrigin($group),
                'Group is assigned to another queue',
            );
            list($size, $done) = await self::itemCounts($scope, $id);
            invariant($done < $size, 'Group already completed');
            await $this->addGroupSteps($scope, $id, $group, $steps);
        };
        if ($tx is nonnull) await $tx->savepoint($stage);
        else
            await $this->db
                ->transaction(
                    $stage,
                    1,
                    $this->db->dialect() === \Lara\Dialect::SQLITE,
                );
    }

    private function controlsOrigin(\Lara\RawRow $group): bool {
        $origin = self::storedRoute($group['origin_target'] ?? null);
        return $origin is null || $origin === self::route($this->jobs);
    }

    private async function addGroupSteps(
        \Lara\Transaction $tx,
        string $id,
        \Lara\RawRow $group,
        vec<\Lara\GroupStep> $steps,
        ?int $after = null,
        bool $activate = true,
    ): Awaitable<\Lara\RawRow> {
        if ($steps === vec[]) return $group;
        $mode = \Lara\JobGroupMode::assert(($group['mode'] ?? null) as string);
        $depth = await self::groupDepth($tx, $group);
        $steps = \Lara\JobGroupGraph::normalize(
            new \Lara\JobGroupPlan($mode, $steps),
            $depth,
        )
            ->steps;
        if ($steps === vec[]) return $group;

        if (
            ($group['graph_root'] ?? null) is null &&
            C\any($steps, $step ==> ($step['group'] ?? null) is nonnull)
        ) {
            $group['graph_root'] = $id;
            $group['graph_active'] = 1;
            $group['allow_failures'] ??= 0;
            await $tx->execute(
                \Lara\Sql::raw('UPDATE lara_job_groups SET graph_root = ')
                    ->then(\Lara\Sql::value($id))
                    ->then(\Lara\Sql::raw(
                        ', graph_active = 1, allow_failures = COALESCE(allow_failures, 0)',
                    ))
                    ->then(self::groupId($id)),
            );
        }
        $settings = $this->growthRoutes($group);
        if (
            ($group['member_target'] ?? null) is null ||
            ($group['origin_target'] ?? null) is null
        ) {
            // Record legacy callback and member routes before staging foreign work.
            $origin = self::encodeRoute($settings['origin']);
            $members = self::encodeRoute($settings['defaults']['route']);
            $group['origin_target'] = $origin;
            $group['member_target'] = $members;
            await $tx->execute(
                \Lara\Sql::raw('UPDATE lara_job_groups SET origin_target = ')
                    ->then(\Lara\Sql::value($origin))
                    ->then(\Lara\Sql::raw(', member_target = '))
                    ->then(\Lara\Sql::value($members))
                    ->then(self::groupId($id)),
            );
        }
        $positions = await \Lara\JobGroupOrder::reserve(
            $tx,
            $id,
            C\count($steps),
            $after,
        );
        $batch = $mode === \Lara\JobGroupMode::BATCH
            ? $id
            : ($group['graph_batch'] ?? null) as ?string;
        $stage = $activate &&
            $mode === \Lara\JobGroupMode::BATCH &&
            \Lara\Value::integer($group['graph_active'] ?? 1) === 1;
        foreach ($steps as $index => $step) {
            $position = $positions[$index];
            await $this->insertPlannedStep(
                $tx,
                shape(
                    'root' => ($group['graph_root'] ?? $id) as string,
                    'parent' => $id,
                    'slot' => $position['position'],
                    'batch' => $batch,
                ),
                $step,
                $position['order'],
                $settings['defaults'],
                $settings['origin'],
                $stage,
            );
        }
        return $group;
    }

    private function growthRoutes(\Lara\RawRow $group): \Lara\GroupGrowth {
        $origin = self::storedRoute($group['origin_target'] ?? null) ??
            self::route($this->jobs);
        return shape(
            'origin' => $origin,
            'defaults' => shape(
                'route' => self::storedRoute($group['member_target'] ?? null) ??
                    $origin,
                'explicit' => \Lara\Value::integer(
                    $group['member_queue_explicit'] ?? 0,
                ) ===
                    1,
            ),
        );
    }

    private static async function groupDepth(
        \Lara\Transaction $tx,
        \Lara\RawRow $group,
    ): Awaitable<int> {
        $depth = 1;
        $parent = $group['graph_parent'] ?? null;
        while ($parent is string) {
            invariant(
                $depth < \Lara\JobGroupGraph::MAX_DEPTH,
                'Job group nesting is too deep',
            );
            $query = \Lara\Sql::raw('SELECT graph_parent FROM lara_job_groups')
                ->then(self::groupId($parent));
            $row = (
                await $tx->execute(\Lara\JobGroupGraph::current($tx, $query))
            )['rows'][0] ??
                null;
            invariant($row is nonnull, 'Job group parent is unavailable');
            $parent = $row['graph_parent'] ?? null;
            $depth++;
        }
        return $depth;
    }

    private async function cancelLocked(
        \Lara\Transaction $tx,
        string $id,
        \Lara\RawRow $group,
        ?\Lara\RawRow $history = null,
        \Lara\GroupOutcome $outcome = \Lara\GroupOutcome::CANCELLED,
        bool $includeCatch = false,
    ): Awaitable<void> {
        await $tx->execute(
            \Lara\Sql::raw('UPDATE lara_job_groups SET cancelled = 1')->then(
                self::groupId($id),
            ),
        );
        if (($group['allow_failures'] ?? null) is nonnull) {
            if (($group['graph_root'] ?? null) is nonnull)
                await $this->cancelGraphChildren($tx, $id);
            if ($history is null) $history = await self::history($tx, $id);
            await $this->finishGroup(
                $tx,
                $id,
                $group,
                $history,
                $outcome,
                $includeCatch,
            );
        }
    }

    private async function cancelGraphChildren(
        \Lara\Transaction $tx,
        string $id,
    ): Awaitable<void> {
        foreach (await \Lara\JobGroupGraph::descendants($tx, $id) as $childId) {
            $child = await self::lockGroup($tx, $childId);
            if ($child is null || self::closed($child)) continue;
            await $tx->execute(
                \Lara\Sql::raw('UPDATE lara_job_groups SET cancelled = 1')
                    ->then(self::groupId($childId)),
            );
            await $tx->execute(
                \Lara\Sql::raw(
                    'UPDATE lara_job_group_history SET finished = 1, graph_outcome = ',
                )
                    ->then(\Lara\Sql::value(\Lara\GroupOutcome::CANCELLED))
                    ->then(\Lara\Sql::raw(', touched = '))
                    ->then(\Lara\Sql::value(\time()))
                    ->then(self::groupId($childId)),
            );
            if (\Lara\Value::integer($child['graph_active'] ?? 0) === 1) {
                $history = await self::history($tx, $childId);
                await $this->stageCallbacks(
                    $tx,
                    $history['final_callbacks'] ?? null,
                    $child,
                );
            }
        }
    }

    public async function cancel(string $id): Awaitable<bool> {
        return await $this->db->transaction(
            async $tx ==> {
                $group = await self::lockGroup($tx, $id);
                if ($group is null || self::closed($group)) return false;
                await $this->cancelLocked($tx, $id, $group);
                return true;
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public async function prune(int $before): Awaitable<int> {
        invariant($before <= \time(), 'Cutoff cannot be in the future');
        $result = await $this->db->execute(
            \Lara\Sql::raw(
                'SELECT h.id FROM lara_job_group_history h JOIN lara_job_groups g ON g.id = h.id WHERE (g.graph_root IS NULL OR g.graph_root = g.id) AND finished = 1 AND touched <= ',
            )->then(\Lara\Sql::value($before)),
        );
        $count = 0;
        foreach ($result['rows'] as $row) {
            $id = ($row['id'] ?? null) as string;
            $removed = await $this->db->transaction(
                async $tx ==> {
                    $group = await self::lockGroup($tx, $id);
                    if ($group is null) return 0;
                    $children = vec[];
                    if (($group['graph_root'] ?? null) is nonnull)
                        $children =
                            await \Lara\JobGroupGraph::descendants($tx, $id);
                    foreach ($children as $childId) {
                        $child = await self::lockGroup($tx, $childId);
                        if ($child is null) continue;
                        $data = (
                            await $tx->execute(\Lara\JobGroupGraph::current(
                                $tx,
                                \Lara\Sql::raw(
                                    'SELECT touched FROM lara_job_group_history',
                                )
                                    ->then(self::groupId($childId)),
                            ))
                        )['rows'][0] ??
                            dict[];
                        if (
                            \Lara\Value::integer($data['touched'] ?? 0) >
                                $before ||
                            (
                                \Lara\Value::integer(
                                    $child['graph_active'] ?? 0,
                                ) ===
                                    1 &&
                                \Lara\Value::integer(
                                    $child['finished'] ?? 0,
                                ) ===
                                    0
                            )
                        ) return 0;
                    }
                    $match = \Lara\Sql::raw(' WHERE id = ')->then(
                        \Lara\Sql::value($id),
                    );
                    $deleted = await $tx->execute(
                        \Lara\Sql::raw('DELETE FROM lara_job_group_history')
                            ->then($match)
                            ->then(\Lara\Sql::raw(
                                ' AND finished = 1 AND touched <= ',
                            ))
                            ->then(\Lara\Sql::value($before)),
                    );
                    if ($deleted['affected'] === 0) return 0;
                    $children[] = $id;
                    foreach ($children as $member) {
                        if ($member !== $id)
                            await $tx->execute(
                                \Lara\Sql::raw(
                                    'DELETE FROM lara_job_group_history',
                                )->then(self::groupId($member)),
                            );
                        await $tx->execute(
                            \Lara\Sql::raw(
                                'DELETE FROM lara_job_items WHERE group_id = ',
                            )
                                ->then(\Lara\Sql::value($member)),
                        );
                        await $tx->execute(
                            \Lara\Sql::raw('DELETE FROM lara_job_groups')->then(
                                self::groupId($member),
                            ),
                        );
                    }
                    return 1;
                },
                1,
                $this->db->dialect() === \Lara\Dialect::SQLITE,
            );
            $count += $removed;
        }
        return $count;
    }
    public async function progress(
        string $id,
    ): Awaitable<?\Lara\GroupProgress> {
        $scope = \Lara\Sql::value($id);
        $group = await $this->groupType($id);
        if ($group is null) return null;
        $query = ($group['graph_root'] ?? null) is null
            ? \Lara\Sql::raw(
                'SELECT g.mode, g.cancelled, h.finished, COUNT(i.group_id) AS total, SUM(i.completed) AS completed, SUM(i.has_error) AS errors, COUNT(i.failure) AS failed FROM lara_job_groups g LEFT JOIN lara_job_group_history h ON h.id = g.id LEFT JOIN lara_job_items i ON i.group_id = g.id WHERE g.id = ',
            )->then($scope)
                ->then(
                    \Lara\Sql::raw(
                        ' GROUP BY g.id, g.mode, g.cancelled, h.finished',
                    ),
                )
            : \Lara\Sql::raw(
                'SELECT g.mode, g.cancelled, h.finished, stats.total, stats.completed, stats.errors, stats.failed FROM lara_job_groups g LEFT JOIN lara_job_group_history h ON h.id = g.id CROSS JOIN (SELECT COUNT(*) AS total, SUM(i.completed) AS completed, SUM(i.has_error) AS errors, COUNT(i.failure) AS failed',
            )->then(\Lara\JobGroupGraph::visibleItems($id))
                ->then(\Lara\Sql::raw(') stats WHERE g.id = '))
                ->then($scope);
        $row = (await $this->db->execute($query))['rows'][0] ?? null;
        if ($row is null) return null;
        return shape(
            'mode' => ($row['mode'] ?? null) as string,
            'total' => \Lara\Value::integer($row['total'] ?? 0),
            'completed' => \Lara\Value::integer($row['completed'] ?? 0),
            'errors' => \Lara\Value::integer($row['errors'] ?? 0),
            'failed' => \Lara\Value::integer($row['failed'] ?? 0),
            'finished' => self::finished($row),
            'cancelled' =>
                \Lara\Value::integer($row['cancelled'] ?? null) === 1,
        );
    }

    private async function groupType(string $id): Awaitable<?\Lara\RawRow> {
        return (
            await $this->db->execute(
                \Lara\Sql::raw(
                    'SELECT graph_root FROM lara_job_groups WHERE id = ',
                )
                    ->then(\Lara\Sql::value($id)),
            )
        )['rows'][0] ??
            null;
    }

    public async function children(
        string $id,
    ): Awaitable<vec<\Lara\GroupChild>> {
        $result = await $this->db->execute(
            \Lara\Sql::raw(
                'SELECT g.id, g.mode, g.graph_slot FROM lara_job_groups g JOIN lara_job_items i ON i.group_id = g.graph_parent AND i.position_no = g.graph_slot WHERE g.graph_parent = ',
            )->then(\Lara\Sql::value($id))
                ->then(\Lara\Sql::raw(
                    ' ORDER BY COALESCE(i.chain_order, i.position_no), i.position_no',
                )),
        );
        return Vec\map(
            $result['rows'],
            $row ==> shape(
                'id' => ($row['id'] ?? null) as string,
                'position' => \Lara\Value::integer($row['graph_slot'] ?? null),
                'mode' => \Lara\JobGroupMode::assert(
                    ($row['mode'] ?? null) as string,
                ),
            ),
        );
    }

    public async function failures(
        string $id,
    ): Awaitable<vec<\Lara\GroupFailure>> {
        $scope = \Lara\Sql::value($id);
        $group = await $this->groupType($id);
        if ($group is null) return vec[];
        $query = ($group['graph_root'] ?? null) is null
            ? \Lara\Sql::raw(
                'SELECT position_no, name, failure FROM lara_job_items WHERE failure IS NOT NULL AND group_id = ',
            )
                ->then($scope)
                ->then(\Lara\Sql::raw(' ORDER BY position_no'))
            : \Lara\Sql::raw(
                'SELECT i.group_id, i.position_no, i.name, i.failure, i.child_group_id',
            )->then(\Lara\JobGroupGraph::visibleItems($id))
                ->then(\Lara\Sql::raw(
                    ' AND i.failure IS NOT NULL ORDER BY i.group_id, i.position_no',
                ));
        $result = await $this->db->execute($query);
        return Vec\map(
            $result['rows'],
            $row ==> {
                $result = shape(
                    'position' =>
                        \Lara\Value::integer($row['position_no'] ?? null),
                    'name' => ($row['name'] ?? null) as string,
                    'exception' => ($row['failure'] ?? null) as string,
                );
                $owner = $row['group_id'] ?? null;
                if ($owner is string && $owner !== $id)
                    $result['group_id'] = $owner;
                $child = $row['child_group_id'] ?? null;
                if ($child is string) $result['child_group_id'] = $child;
                return $result;
            },
        );
    }

    public async function retryFailed(string $id): Awaitable<int> {
        $route = $this->retryRoute;
        if ($route is null) return 0;
        return await $this->db->transaction(
            async $tx ==> {
                $group = await self::lockGroup($tx, $id);
                if (
                    $group is null ||
                    ($group['mode'] ?? null) !== \Lara\JobGroupMode::BATCH ||
                    ($group['queue_route'] ?? null) !== $route ||
                    !$this->controlsOrigin($group) ||
                    \Lara\Value::integer($group['cancelled'] ?? null) !== 0 ||
                    \Lara\Value::integer($group['allow_failures'] ?? 0) !== 1
                ) return 0;
                if (
                    ($group['graph_outcome'] ?? null) is nonnull &&
                    !self::finished($group)
                ) return 0;
                $failed = await self::failedMembers(
                    $tx,
                    $id,
                    ($group['graph_root'] ?? null) is nonnull,
                );
                if ($failed === vec[]) return 0;
                await $tx->execute(
                    \Lara\Sql::raw(
                        'UPDATE lara_job_group_history SET finished = 0, graph_outcome = NULL, touched = ',
                    )
                        ->then(\Lara\Sql::value(\time()))
                        ->then(self::groupId($id)),
                );
                foreach ($failed as $row) {
                    $owner = ($row['group_id'] ?? null) as string;
                    $position =
                        \Lara\Value::integer($row['position_no'] ?? null);
                    $generation =
                        \Lara\Value::integer($row['generation'] ?? null);
                    if ($owner !== $id)
                        await self::reopenBranch($tx, $id, $owner);
                    await $tx->execute(
                        \Lara\Sql::raw(
                            'UPDATE lara_job_items SET generation = generation + 1, has_error = 0, failure = NULL',
                        )->then(
                            self::itemMatch($owner, $position, $generation),
                        ),
                    );
                    await $this->stageItem(
                        $tx,
                        $owner,
                        $position,
                        $this->memberTarget($row),
                        $generation + 1,
                    );
                }
                return C\count($failed);
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    private static async function failedMembers(
        \Lara\Transaction $tx,
        string $id,
        bool $graph,
    ): Awaitable<vec<\Lara\RawRow>> {
        $scope = \Lara\Sql::value($id);
        $query = $graph
            ? \Lara\Sql::raw(
                'SELECT i.* FROM lara_job_items i JOIN lara_job_groups g ON g.id = i.group_id JOIN lara_job_group_history h ON h.id = g.id WHERE (i.group_id = ',
            )->then($scope)
                ->then(\Lara\Sql::raw(' OR g.graph_batch = '))
                ->then($scope)
                ->then(\Lara\Sql::raw(
                    ') AND i.completed = 0 AND i.failure IS NOT NULL AND i.child_group_id IS NULL AND i.graph_callback IS NULL AND g.cancelled = 0 AND (h.graph_outcome IS NULL OR h.finished = 1) ORDER BY i.group_id, i.position_no',
                ))
            : \Lara\Sql::raw(
                'SELECT * FROM lara_job_items WHERE completed = 0 AND failure IS NOT NULL AND group_id = ',
            )
                ->then($scope)
                ->then(\Lara\Sql::raw(' ORDER BY position_no'));
        return (
            await $tx->execute(\Lara\JobGroupGraph::current($tx, $query))
        )['rows'];
    }

    private static async function reopenBranch(
        \Lara\Transaction $tx,
        string $batch,
        string $chain,
    ): Awaitable<void> {
        await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_job_group_history SET finished = 0, graph_outcome = NULL, touched = ',
            )
                ->then(\Lara\Sql::value(\time()))
                ->then(self::groupId($chain)),
        );
        await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_job_items SET completed = 0, graph_hold = NULL WHERE group_id = ',
            )
                ->then(\Lara\Sql::value($chain))
                ->then(\Lara\Sql::raw(' AND graph_hold = 1')),
        );
        await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_job_items SET completed = 0, failure = NULL, has_error = 0 WHERE group_id = ',
            )
                ->then(\Lara\Sql::value($batch))
                ->then(\Lara\Sql::raw(' AND child_group_id = '))
                ->then(\Lara\Sql::value($chain)),
        );
    }

    public function failDelivery(
        string $encoded,
        \Throwable $failure,
        ?string $physical = null,
    ): Awaitable<bool> {
        return $this->db->transaction(
            $tx ==> $this->settleFailure($tx, $encoded, $failure, $physical),
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public async function settleFailure(
        \Lara\Transaction $tx,
        string $encoded,
        \Throwable $failure,
        ?string $physical = null,
    ): Awaitable<bool> {
        list($id, $position, $generation) = self::delivery($encoded);
        $group = await self::lockGroup($tx, $id);
        if ($group is null) return false;
        if ($physical is nonnull) {
            if (await self::isGraphCallback($tx, $id, $position))
                return await $this->completeGraphCallback(
                    $tx,
                    $id,
                    $position,
                    $generation,
                    $physical,
                    $failure,
                );
        }
        if (self::closed($group)) return false;
        // Groups staged before migration retain failed-delivery retry.
        $allowFailures = $group['allow_failures'] ?? null;
        if ($allowFailures is null)
            return (await $this->resolveMember($tx, $encoded, $physical))
                is nonnull;
        $marked = await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_job_items SET has_error = 1, failure = ',
            )
                ->then(\Lara\Sql::value(\get_class($failure)))
                ->then(self::itemMatch($id, $position, $generation, $physical))
                ->then(
                    $this->memberRoute(
                        \Lara\Sql::value(
                            ($group['queue_route'] ?? null) as ?string,
                        ),
                    ),
                )
                ->then(
                    \Lara\Sql::raw(' AND completed = 0 AND failure IS NULL'),
                ),
        );
        if ($marked['affected'] === 0) return false;
        await $this->afterGroupFailure($tx, $id, $position, $group);
        return true;
    }

    private async function afterGroupFailure(
        \Lara\Transaction $tx,
        string $id,
        int $position,
        \Lara\RawRow $group,
    ): Awaitable<void> {
        $mode = \Lara\JobGroupMode::assert(($group['mode'] ?? null) as string);
        $allow = \Lara\Value::integer($group['allow_failures'] ?? 0) === 1;
        $child = ($group['graph_parent'] ?? null) is string;
        $history = await self::history($tx, $id);
        $includeCatch = false;
        if (\Lara\Value::integer($history['caught'] ?? 0) === 0) {
            await $tx->execute(
                \Lara\Sql::raw('UPDATE lara_job_group_history SET caught = 1')
                    ->then(self::groupId($id)),
            );
            $includeCatch = $child && !$allow;
            if (!$includeCatch)
                await $this->stageCallbacks(
                    $tx,
                    $history['failure_callbacks'] ?? null,
                    $group,
                );
        }
        if ($allow) {
            await $this->advanceGroup($tx, $id, $mode, $group);
            return;
        }
        if ($mode === \Lara\JobGroupMode::CHAIN && $child) {
            await self::holdGraphSuffix($tx, $id, $position);
            await $this->finishGroup(
                $tx,
                $id,
                $group,
                $history,
                \Lara\GroupOutcome::FAILED,
                $includeCatch,
            );
            return;
        }
        await $this->cancelLocked(
            $tx,
            $id,
            $group,
            $history,
            \Lara\GroupOutcome::FAILED,
            $includeCatch,
        );
    }

    private static async function holdGraphSuffix(
        \Lara\Transaction $tx,
        string $id,
        int $position,
    ): Awaitable<void> {
        $after = await \Lara\JobGroupOrder::after($tx, $id, $position);
        await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_job_items SET completed = 1, graph_hold = 1 WHERE group_id = ',
            )
                ->then(\Lara\Sql::value($id))
                ->then($after)
                ->then(\Lara\Sql::raw(
                    ' AND completed = 0 AND failure IS NULL AND graph_callback IS NULL',
                )),
        );
    }

    public function skipDelivery(
        string $encoded,
        string $delivery,
    ): Awaitable<bool> {
        return $this->db->transaction(
            $tx ==> $this->settleMissing($tx, $encoded, $delivery),
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    public async function settleMissing(
        \Lara\Transaction $tx,
        string $encoded,
        string $delivery,
    ): Awaitable<bool> {
        list($id, $position, $generation) = self::delivery($encoded);
        $group = await self::lockGroup($tx, $id);
        if ($group is null) return false;
        if (await self::isGraphCallback($tx, $id, $position))
            return await $this->completeGraphCallback(
                $tx,
                $id,
                $position,
                $generation,
                $delivery,
            );
        if (self::closed($group)) return false;

        $skip = \Lara\Sql::raw(
            'UPDATE lara_job_items SET completed = 1, has_error = 0',
        );
        $pending = \Lara\Sql::raw(' AND completed = 0 AND failure IS NULL');
        $marked = await $tx->execute(
            $skip->then(self::itemMatch($id, $position, $generation, $delivery))
                ->then(
                    $this->memberRoute(
                        \Lara\Sql::value(
                            ($group['queue_route'] ?? null) as ?string,
                        ),
                    ),
                )
                ->then($pending),
        );
        if ($marked['affected'] !== 1) return false;

        if (($group['mode'] ?? null) === \Lara\JobGroupMode::CHAIN) {
            $after = await \Lara\JobGroupOrder::after($tx, $id, $position);
            await $tx->execute(
                $skip->then(\Lara\Sql::raw(' WHERE group_id = '))
                    ->then(\Lara\Sql::value($id))
                    ->then($after)
                    ->then($pending)
                    ->then(\Lara\Sql::raw(' AND graph_callback IS NULL')),
            );
            await $this->finishGroup(
                $tx,
                $id,
                $group,
                await self::history($tx, $id),
                \Lara\GroupOutcome::SKIPPED,
            );
        } else {
            await $this->advanceGroup(
                $tx,
                $id,
                \Lara\JobGroupMode::BATCH,
                $group,
            );
        }
        return true;
    }

    private async function finishGroup(
        \Lara\Transaction $tx,
        string $id,
        \Lara\RawRow $group,
        \Lara\RawRow $history,
        \Lara\GroupOutcome $outcome,
        bool $includeCatch = false,
    ): Awaitable<void> {
        $succeeded = $outcome === \Lara\GroupOutcome::SUCCEEDED;
        if (($group['graph_root'] ?? null) is nonnull) {
            if (($history['graph_outcome'] ?? null) is nonnull) return;
            await $tx->execute(
                \Lara\Sql::raw(
                    'UPDATE lara_job_group_history SET graph_outcome = ',
                )
                    ->then(\Lara\Sql::value($outcome))
                    ->then(\Lara\Sql::raw(', touched = '))
                    ->then(\Lara\Sql::value(\time()))
                    ->then(self::groupId($id)),
            );
            if (($group['graph_parent'] ?? null) is string) {
                $pending = await $this->stageGraphCallbacks(
                    $tx,
                    $id,
                    $group,
                    $history,
                    $succeeded,
                    $includeCatch,
                );
                if (!$pending)
                    await $this->finishGraphNode($tx, $id, $group, $outcome);
                return;
            }
        }
        await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_job_group_history SET finished = 1, touched = ',
            )
                ->then(\Lara\Sql::value(\time()))
                ->then(self::groupId($id)),
        );
        $callback = $history['completion_job'] ?? null;
        if ($succeeded && $callback is string) {
            $target = $this->openRoute(
                self::storedRoute($history['completion_target'] ?? null) ??
                    self::storedRoute($group['origin_target'] ?? null),
            );
            await $target->enqueue(
                $tx,
                $callback,
                \base64_decode(
                    ($history['completion_payload'] ?? '') as string,
                    true,
                ) as string,
                0,
            );
        }
        await $this->stageCallbacks(
            $tx,
            $history['final_callbacks'] ?? null,
            $group,
        );
    }

    private async function finishGraphNode(
        \Lara\Transaction $tx,
        string $id,
        \Lara\RawRow $group,
        \Lara\GroupOutcome $outcome,
    ): Awaitable<void> {
        await $tx->execute(
            \Lara\Sql::raw(
                'UPDATE lara_job_group_history SET finished = 1, touched = ',
            )
                ->then(\Lara\Sql::value(\time()))
                ->then(self::groupId($id)),
        );
        $parent = ($group['graph_parent'] ?? null) as ?string;
        if ($parent is null) return;
        $parentRow = await self::lockGroup($tx, $parent);
        if ($parentRow is null || self::closed($parentRow)) return;
        $mode =
            \Lara\JobGroupMode::assert(($parentRow['mode'] ?? null) as string);
        $position = \Lara\Value::integer($group['graph_slot'] ?? null);
        $continue = $outcome === \Lara\GroupOutcome::SUCCEEDED ||
            (
                $outcome === \Lara\GroupOutcome::SKIPPED &&
                $mode === \Lara\JobGroupMode::BATCH
            ) ||
            (
                $outcome === \Lara\GroupOutcome::FAILED &&
                ($group['mode'] ?? null) === \Lara\JobGroupMode::BATCH &&
                \Lara\Value::integer($group['allow_failures'] ?? 0) === 1
            );
        $error = $continue
            ? null
            : (
                $outcome === \Lara\GroupOutcome::CANCELLED
                    ? 'NestedGroupCancelled'
                    : 'NestedGroupFailed'
            );
        $changed = await $tx->execute(
            \Lara\Sql::raw('UPDATE lara_job_items SET completed = ')
                ->then(\Lara\Sql::value((int)$continue))
                ->then(\Lara\Sql::raw(', failure = '))
                ->then(\Lara\Sql::value($error))
                ->then(\Lara\Sql::raw(', has_error = '))
                ->then(\Lara\Sql::value((int)!$continue))
                ->then(\Lara\Sql::raw(' WHERE group_id = '))
                ->then(\Lara\Sql::value($parent))
                ->then(\Lara\Sql::raw(' AND position_no = '))
                ->then(\Lara\Sql::value($position))
                ->then(\Lara\Sql::raw(' AND child_group_id = '))
                ->then(\Lara\Sql::value($id))
                ->then(
                    \Lara\Sql::raw(' AND completed = 0 AND failure IS NULL'),
                ),
        );
        if ($changed['affected'] !== 1) return;
        if ($continue)
            await $this->advanceGroup($tx, $parent, $mode, $parentRow);
        else if (
            $outcome === \Lara\GroupOutcome::CANCELLED &&
            $mode === \Lara\JobGroupMode::CHAIN
        )
            await $this->cancelLocked($tx, $parent, $parentRow);
        else
            await $this->afterGroupFailure($tx, $parent, $position, $parentRow);
    }

    private static async function isGraphCallback(
        \Lara\Transaction $tx,
        string $id,
        int $position,
    ): Awaitable<bool> {
        if ($position >= 0) return false;
        $result = await $tx->execute(\Lara\JobGroupGraph::current(
            $tx,
            \Lara\Sql::raw(
                'SELECT graph_callback FROM lara_job_items WHERE group_id = ',
            )
                ->then(\Lara\Sql::value($id))
                ->then(\Lara\Sql::raw(' AND position_no = '))
                ->then(\Lara\Sql::value($position)),
        ));
        return ($result['rows'][0]['graph_callback'] ?? null) is nonnull;
    }

    private async function completeGraphCallback(
        \Lara\Transaction $tx,
        string $id,
        int $position,
        int $generation,
        string $physical,
        ?\Throwable $failure = null,
    ): Awaitable<bool> {
        $settled = await $this->settleGraphCallback(
            $tx,
            $id,
            $position,
            $generation,
            $physical,
            $failure,
        );
        if ($settled is null) return false;
        if ($settled) {
            $group = await self::lockGroup($tx, $id);
            $outcome = $group['graph_outcome'] ?? null;
            invariant(
                $group is nonnull && $outcome is string,
                'Completion callback lost its job group',
            );
            await $this->finishGraphNode(
                $tx,
                $id,
                $group,
                \Lara\GroupOutcome::assert($outcome),
            );
        }
        return true;
    }

    private async function advanceGroup(
        \Lara\Transaction $tx,
        string $id,
        \Lara\JobGroupMode $mode,
        \Lara\RawRow $group,
    ): Awaitable<void> {
        $left = (
            await $tx->execute(\Lara\JobGroupGraph::current(
                $tx,
                \Lara\Sql::raw(
                    'SELECT * FROM lara_job_items WHERE completed = 0 AND failure IS NULL AND graph_callback IS NULL AND group_id = ',
                )->then(\Lara\Sql::value($id))
                    ->then(\Lara\JobGroupOrder::sort())
                    ->then(\Lara\Sql::raw(' LIMIT 1')),
            ))
        )['rows'][0] ??
            null;
        if ($left is nonnull) {
            if ($mode === \Lara\JobGroupMode::CHAIN)
                await $this->stagePlannedItem($tx, $id, $left);
            return;
        }
        $failed = (
            await $tx->execute(\Lara\JobGroupGraph::current(
                $tx,
                \Lara\Sql::raw(
                    'SELECT position_no FROM lara_job_items WHERE failure IS NOT NULL AND graph_callback IS NULL AND group_id = ',
                )->then(\Lara\Sql::value($id))
                    ->then(\Lara\Sql::raw(' LIMIT 1')),
            ))
        )['rows'];
        await $this->finishGroup(
            $tx,
            $id,
            $group,
            await self::history($tx, $id),
            $failed === vec[]
                ? \Lara\GroupOutcome::SUCCEEDED
                : \Lara\GroupOutcome::FAILED,
        );
    }

    public async function resolveMember(
        \Lara\Executor $db,
        string $encoded,
        ?string $physical = null,
    ): Awaitable<?\Lara\GroupMember> {
        list($id, $position, $generation) = self::delivery($encoded);
        $row = (
            await $db->execute(
                \Lara\Sql::raw(
                    'SELECT i.name, i.payload, i.initial_delivery, i.graph_callback, g.mode, g.graph_batch FROM lara_job_items i JOIN lara_job_groups g ON i.group_id = g.id LEFT JOIN lara_job_group_history h ON h.id = g.id',
                )->then(self::itemMatch($id, $position, $generation, $physical))
                    ->then(\Lara\Sql::raw(
                        ' AND i.child_group_id IS NULL AND i.completed = 0 AND i.failure IS NULL AND (i.graph_callback IS NOT NULL OR (g.cancelled = 0 AND h.graph_outcome IS NULL))',
                    ))
                    ->then($this->memberRoute(\Lara\Sql::raw('g.queue_route'))),
            )
        )['rows'][0] ??
            null;
        if ($row is null) return null;
        $callback = ($row['graph_callback'] ?? null) is nonnull;
        return shape(
            'name' => ($row['name'] ?? null) as string,
            'payload' => \base64_decode(
                ($row['payload'] ?? null) as string,
                true,
            ) as string,
            'initial_delivery' => ($row['initial_delivery'] ?? null) as ?string,
            'generation' => $generation,
            'batch_id' => $callback
                ? null
                : (
                    ($row['mode'] ?? null) === \Lara\JobGroupMode::BATCH
                        ? $id
                        : ($row['graph_batch'] ?? null) as ?string
                ),
            'chain_id' => !$callback &&
                ($row['mode'] ?? null) === \Lara\JobGroupMode::CHAIN
                ? $id
                : null,
            'graph_callback' => $callback,
        );
    }

    public async function misroutedDelivery(
        \Lara\Executor $db,
        string $encoded,
        string $physical,
    ): Awaitable<bool> {
        list($id, $position, $generation) = self::delivery($encoded);
        $result = await $db->execute(
            \Lara\Sql::raw(
                'SELECT i.group_id FROM lara_job_items i JOIN lara_job_groups g ON i.group_id = g.id LEFT JOIN lara_job_group_history h ON h.id = g.id',
            )->then(self::itemMatch($id, $position, $generation, $physical))
                ->then(\Lara\Sql::raw(
                    ' AND i.child_group_id IS NULL AND i.completed = 0 AND i.failure IS NULL AND (i.graph_callback IS NOT NULL OR (g.cancelled = 0 AND h.graph_outcome IS NULL)) AND i.delivery_route IS NOT NULL AND NOT (',
                ))
                ->then($this->exactDeliveryRoute())
                ->then(\Lara\Sql::raw(')')),
        );
        return $result['rows'] !== vec[];
    }

    public async function run(
        \Lara\JobAttempt $attempt,
        string $encoded,
        (function(
            string,
            string,
            string,
            string,
        ): Awaitable<?\Lara\JobResume>) $invoke,
    ): Awaitable<?\Lara\JobResume> {
        list($group, $index, $generation) = self::delivery($encoded);
        $match = self::itemMatch($group, $index, $generation, $attempt->id);
        $member = await $this->resolveMember($this->db, $encoded, $attempt->id);
        if ($member is null) return null;
        try {
            $resume = await $invoke(
                $attempt->id,
                $member['name'],
                $member['payload'],
                $member['initial_delivery'] ?? $attempt->id,
            );
        } catch (\Throwable $error) {
            if (
                !($error is \Lara\ReleaseJob) &&
                !($error is \Lara\JobModelMissing) &&
                !($error is \Lara\InvalidJobPayload)
            )
                await $this->db->execute(
                    \Lara\Sql::raw('UPDATE lara_job_items SET has_error = 1')
                        ->then($match)
                        ->then(\Lara\Sql::raw(
                            ' AND completed = 0 AND failure IS NULL',
                        )),
                );
            throw $error;
        }
        if ($resume is nonnull) return $resume;
        $changes = $attempt->batchChanges();
        $chain = $attempt->chainChanges();
        await $this->db->transaction(
            async $tx ==> {
                $groupRow = await self::lockGroup($tx, $group);
                if ($groupRow is null) return;
                if ($member['graph_callback']) {
                    await $this->completeGraphCallback(
                        $tx,
                        $group,
                        $index,
                        $generation,
                        $attempt->id,
                    );
                    return;
                }
                if (self::closed($groupRow)) return;
                $marked = await $tx->execute(
                    \Lara\Sql::raw(
                        'UPDATE lara_job_items SET completed = 1, has_error = 0',
                    )
                        ->then($match)
                        ->then(
                            $this->memberRoute(
                                \Lara\Sql::value(($groupRow['queue_route'] ?? null) as ?string),
                            ),
                        )
                        ->then(\Lara\Sql::raw(' AND completed = 0 AND failure IS NULL')),
                );
                if ($marked['affected'] === 0) return;
                $mode =
                    \Lara\JobGroupMode::assert(($groupRow['mode'] ?? null) as string);
                if ($mode === \Lara\JobGroupMode::CHAIN) {
                    $groupRow = await $this->addGroupSteps(
                        $tx,
                        $group,
                        $groupRow,
                        $chain['prepend'],
                        $index,
                    );
                    $groupRow = await $this->addGroupSteps(
                        $tx,
                        $group,
                        $groupRow,
                        $chain['append'],
                    );
                } else {
                    $steps = Vec\concat($chain['prepend'], $chain['append']);
                    if ($steps !== vec[])
                        $groupRow = await $this->addGroupSteps(
                            $tx,
                            $group,
                            $groupRow,
                            vec[
                                shape(
                                    'group' =>
                                        new \Lara\JobGroupPlan(\Lara\JobGroupMode::CHAIN, $steps),
                                ),
                            ],
                            null,
                            !$changes['cancel'],
                        );
                }
                if ($changes['steps'] !== vec[] || $changes['cancel']) {
                    $batchId = $attempt->batchId();
                    invariant($batchId is nonnull, 'Only a member can change its batch');
                    $batchRow = $groupRow;
                    if ($batchId !== $group)
                        $batchRow = await self::lockGroup($tx, $batchId);
                    if ($batchRow is null || self::closed($batchRow)) return;
                    invariant(
                        ($batchRow['mode'] ?? null) === \Lara\JobGroupMode::BATCH,
                        'Only a member can change its batch',
                    );
                    $batchRow = await $this->addGroupSteps(
                        $tx,
                        $batchId,
                        $batchRow,
                        $changes['steps'],
                        null,
                        !$changes['cancel'],
                    );
                    if ($changes['cancel']) {
                        await $this->cancelLocked($tx, $batchId, $batchRow);
                        return;
                    }
                    if ($batchId === $group) $groupRow = $batchRow;
                }
                await $this->advanceGroup($tx, $group, $mode, $groupRow);
            },
            1,
            $this->db->dialect() === \Lara\Dialect::SQLITE,
        );
        return null;
    }
}
