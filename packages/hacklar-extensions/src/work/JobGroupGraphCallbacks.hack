namespace Hacklar;

use type HackCompat\{RawRow};

use namespace HH\Lib\Vec;

trait JobGroupGraphCallbacks {
    abstract protected static function storedRoute(mixed $value): ?GroupRoute;
    abstract protected static function decodeRoute(mixed $value): GroupRoute;
    abstract protected static function decodeCallbacks(
        string $encoded,
    ): vec<mixed>;
    abstract protected static function itemMatch(
        string $id,
        int $position,
        int $generation,
        ?string $physical = null,
    ): Sql;
    abstract protected function openRoute(?GroupRoute $route): JobQueue;
    abstract protected function memberTarget(RawRow $item): JobQueue;
    abstract protected function exactDeliveryRoute(): Sql;
    abstract protected function stageItem(
        Transaction $tx,
        string $id,
        int $position,
        JobQueue $target,
        int $generation = 0,
    ): Awaitable<void>;

    private async function stageGraphCallbacks(
        Transaction $tx,
        string $id,
        RawRow $group,
        RawRow $history,
        bool $succeeded,
        bool $includeCatch = false,
    ): Awaitable<bool> {
        $origin = static::storedRoute($group['origin_target'] ?? null);
        $callbacks = vec[];
        $completion = $history['completion_job'] ?? null;
        if ($succeeded && $completion is string) {
            $callbacks[] = tuple(
                $completion,
                ($history['completion_payload'] ?? '') as string,
                static::storedRoute($history['completion_target'] ?? null) ??
                    $origin,
            );
        }
        foreach (
            vec[
                $includeCatch ? ($history['failure_callbacks'] ?? null) : null,
                $history['final_callbacks'] ?? null,
            ] as $encoded
        ) {
            if ($encoded is null) continue;
            foreach (static::decodeCallbacks($encoded as string) as $entry) {
                $parts = $entry as vec<_>;
                $route = $parts[2] ?? null;
                $callbacks[] = tuple(
                    $parts[0] as string,
                    $parts[1] as string,
                    $route is null ? $origin : static::decodeRoute($route),
                );
            }
        }
        if ($callbacks === vec[]) return false;

        // Hidden callbacks occupy negative positions so appended members and
        // completed callbacks from an earlier settlement keep their identities.
        $first = Sql::raw(
            'SELECT position_no FROM lara_job_items WHERE graph_callback IS NOT NULL AND group_id = ',
        )->then(Sql::value($id))
            ->then(Sql::raw(' ORDER BY position_no LIMIT 1'));
        $row = (
            await $tx->execute(JobGroupGraph::current($tx, $first))
        )['rows'][0] ??
            null;
        $start = -Value::integer($row['position_no'] ?? 0);
        $rows = vec[];
        foreach ($callbacks as $index => list($name, $payload, $route)) {
            $target = $this->openRoute($route);
            $ordinal = $start + $index;
            $rows[] = dict[
                'group_id' => $id,
                'position_no' => -$ordinal - 1,
                'graph_callback' => $ordinal,
                'name' => $name,
                'payload' => $payload,
                'completed' => 0,
                'has_error' => 0,
                'active_delivery' => '',
                'delivery_connection' => $target->groupConnection(),
                'delivery_queue' => $target->groupLane(),
                'delivery_route' => $target->groupRoute(),
            ];
        }
        foreach (Vec\chunk($rows, 80) as $batch)
            await Writes::insert($tx, 'lara_job_items', $batch);
        return await $this->stageNextGraphCallback($tx, $id);
    }

    // Under the group lock, true releases the parent and false stages the next
    // callback. Null means the receipt no longer owns an unfinished callback.
    private async function settleGraphCallback(
        Transaction $tx,
        string $id,
        int $position,
        int $generation,
        string $physical,
        ?\Throwable $failure = null,
    ): Awaitable<?bool> {
        if ($physical === '') return null;
        $marked = await $tx->execute(
            Sql::raw('UPDATE lara_job_items SET completed = 1, has_error = ')
                ->then(Sql::value($failure is null ? 0 : 1))
                ->then(Sql::raw(', failure = '))
                ->then(
                    Sql::value($failure is null ? null : \get_class($failure)),
                )
                ->then(static::itemMatch($id, $position, $generation))
                ->then(Sql::raw(
                    ' AND graph_callback IS NOT NULL AND completed = 0 AND active_delivery = ',
                ))
                ->then(Sql::value($physical))
                ->then(Sql::raw(' AND '))
                ->then($this->exactDeliveryRoute()),
        );
        if ($marked['affected'] !== 1) return null;
        return !await $this->stageNextGraphCallback($tx, $id);
    }

    private async function stageNextGraphCallback(
        Transaction $tx,
        string $id,
    ): Awaitable<bool> {
        $pending = Sql::raw(
            'SELECT position_no, generation, active_delivery, delivery_connection, delivery_queue, delivery_route FROM lara_job_items WHERE graph_callback IS NOT NULL AND completed = 0 AND group_id = ',
        )->then(Sql::value($id))
            ->then(Sql::raw(' ORDER BY graph_callback LIMIT 1'));
        $next = (
            await $tx->execute(JobGroupGraph::current($tx, $pending))
        )['rows'][0] ??
            null;
        if ($next is null) return false;
        if (($next['active_delivery'] ?? null) === '')
            await $this->stageItem(
                $tx,
                $id,
                Value::integer($next['position_no'] ?? null),
                $this->memberTarget($next),
                Value::integer($next['generation'] ?? null),
            );
        return true;
    }
}
