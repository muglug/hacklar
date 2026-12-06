namespace Hacklar;
abstract final class JobGroupOrder {
    public static async function reserve(
        \Hacklar\Transaction $tx,
        string $id,
        int $count,
        ?int $afterPosition = null,
    ): Awaitable<vec<shape('position' => int, 'order' => int)>> {
        invariant($count >= 0, 'Invalid job group insertion count');
        if ($count === 0) return vec[];

        $scope = self::members($id);
        $query = \Hacklar\Sql::raw(
            'SELECT MAX(position_no) AS last_position, MAX(COALESCE(chain_order, position_no)) AS last_order FROM lara_job_items',
        )->then($scope);
        $row = (
            await $tx->execute(\Hacklar\JobGroupGraph::current($tx, $query))
        )['rows'][0];
        $position = \Hacklar\Value::integer($row['last_position'] ?? -1);
        $lastOrder = \Hacklar\Value::integer($row['last_order'] ?? -1);
        // Physical positions use a signed INTEGER on MySQL.
        invariant(
            $count <= 2147483647 - $position &&
                $lastOrder <= \PHP_INT_MAX - $count,
            'Job group position or order is exhausted',
        );

        $order = $lastOrder;
        if ($afterPosition is nonnull) {
            $order = await self::anchor($tx, $id, $afterPosition);
            // Retry-held entries remain part of the unrun tail.
            await $tx->execute(
                \Hacklar\Sql::raw(
                    'UPDATE lara_job_items SET chain_order = COALESCE(chain_order, position_no) + ',
                )->then(\Hacklar\Sql::value($count))
                    ->then($scope)
                    ->then(self::later($order))
                    ->then(\Hacklar\Sql::raw(
                        ' AND ((completed = 0 AND failure IS NULL) OR graph_hold = 1)',
                    )),
            );
        }

        $reserved = vec[];
        for ($offset = 1; $offset <= $count; $offset++) {
            $reserved[] = shape(
                'position' => $position + $offset,
                'order' => $order + $offset,
            );
        }
        return $reserved;
    }

    public static async function after(
        \Hacklar\Transaction $tx,
        string $id,
        int $position,
    ): Awaitable<\Hacklar\Sql> {
        return self::later(await self::anchor($tx, $id, $position));
    }

    public static function sort(): \Hacklar\Sql {
        return \Hacklar\Sql::raw(
            ' ORDER BY COALESCE(chain_order, position_no), position_no',
        );
    }

    private static function members(string $id): \Hacklar\Sql {
        return \Hacklar\Sql::raw(' WHERE group_id = ')
            ->then(\Hacklar\Sql::value($id))
            ->then(\Hacklar\Sql::raw(' AND graph_callback IS NULL'));
    }

    private static function later(int $order): \Hacklar\Sql {
        return \Hacklar\Sql::raw(' AND COALESCE(chain_order, position_no) > ')
            ->then(\Hacklar\Sql::value($order));
    }

    private static async function anchor(
        \Hacklar\Transaction $tx,
        string $id,
        int $position,
    ): Awaitable<int> {
        $query = \Hacklar\Sql::raw(
            'SELECT COALESCE(chain_order, position_no) AS step_order FROM lara_job_items',
        )->then(self::members($id))
            ->then(\Hacklar\Sql::raw(' AND position_no = '))
            ->then(\Hacklar\Sql::value($position));
        $rows = (
            await $tx->execute(\Hacklar\JobGroupGraph::current($tx, $query))
        )['rows'];
        invariant($rows !== vec[], 'Job group insertion anchor is missing');
        return \Hacklar\Value::integer($rows[0]['step_order'] ?? null);
    }
}
