namespace Lara;

abstract final class JobGroupOrder {
  public static async function reserve(
    Transaction $tx,
    string $id,
    int $count,
    ?int $afterPosition = null,
  ): Awaitable<vec<shape('position' => int, 'order' => int)>> {
    invariant($count >= 0, 'Invalid job group insertion count');
    if ($count === 0) return vec[];

    $scope = self::members($id);
    $query = Sql::raw(
      'SELECT MAX(position_no) AS last_position, MAX(COALESCE(chain_order, position_no)) AS last_order FROM lara_job_items',
    )->then($scope);
    $row = (await $tx->execute(JobGroupGraph::current($tx, $query)))['rows'][0];
    $position = Value::integer($row['last_position'] ?? -1);
    $lastOrder = Value::integer($row['last_order'] ?? -1);
    // Physical positions use a signed INTEGER on MySQL.
    invariant(
      $count <= 2147483647 - $position && $lastOrder <= \PHP_INT_MAX - $count,
      'Job group position or order is exhausted',
    );

    $order = $lastOrder;
    if ($afterPosition is nonnull) {
      $order = await self::anchor($tx, $id, $afterPosition);
      // Retry-held entries remain part of the unrun tail.
      await $tx->execute(
        Sql::raw(
          'UPDATE lara_job_items SET chain_order = COALESCE(chain_order, position_no) + ',
        )->then(Sql::value($count))
          ->then($scope)
          ->then(self::later($order))
          ->then(Sql::raw(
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
    Transaction $tx,
    string $id,
    int $position,
  ): Awaitable<Sql> {
    return self::later(await self::anchor($tx, $id, $position));
  }

  public static function sort(): Sql {
    return
      Sql::raw(' ORDER BY COALESCE(chain_order, position_no), position_no');
  }

  private static function members(string $id): Sql {
    return Sql::raw(' WHERE group_id = ')->then(Sql::value($id))
      ->then(Sql::raw(' AND graph_callback IS NULL'));
  }

  private static function later(int $order): Sql {
    return Sql::raw(' AND COALESCE(chain_order, position_no) > ')
      ->then(Sql::value($order));
  }

  private static async function anchor(
    Transaction $tx,
    string $id,
    int $position,
  ): Awaitable<int> {
    $query = Sql::raw(
      'SELECT COALESCE(chain_order, position_no) AS step_order FROM lara_job_items',
    )->then(self::members($id))
      ->then(Sql::raw(' AND position_no = '))
      ->then(Sql::value($position));
    $rows = (await $tx->execute(JobGroupGraph::current($tx, $query)))['rows'];
    invariant($rows !== vec[], 'Job group insertion anchor is missing');
    return Value::integer($rows[0]['step_order'] ?? null);
  }
}
