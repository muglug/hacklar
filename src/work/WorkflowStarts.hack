namespace Lara;

abstract final class WorkflowStarts {
  public static async function reserve(
    Transaction $tx,
    string $key,
    string $candidate,
  ): Awaitable<string> {
    invariant($key !== '', 'An active workflow start key is required');
    $id = Sql::value(\hash('sha256', "workflow-active-start\0".$key) as string);
    $mysql = $tx->dialect() === Dialect::MYSQL;
    await $tx->execute(
      Sql::raw('INSERT INTO lara_workflow_starts (start_id, run_id) VALUES (')
        ->then($id)
        ->then(Sql::raw(', '))
        ->then(Sql::value($candidate))
        ->then(Sql::raw(')'))
        ->then(
          $mysql
            ? Sql::raw(' ON DUPLICATE KEY UPDATE start_id = start_id')
            : Sql::raw(' ON CONFLICT(start_id) DO NOTHING'),
        ),
    );
    $query =
      Sql::raw('SELECT run_id FROM lara_workflow_starts WHERE start_id = ')
        ->then($id);
    if ($mysql) $query = $query->then(Sql::raw(' FOR UPDATE'));
    $rows = (await $tx->execute($query))['rows'];
    $owner = ($rows[0]['run_id'] ?? null) as ?string;
    invariant(
      $owner is nonnull,
      'Workflow start run already has a reservation',
    );
    return $owner;
  }

  public static async function release(
    Transaction $tx,
    string $runId,
  ): Awaitable<void> {
    await $tx->execute(
      Sql::raw('DELETE FROM lara_workflow_starts WHERE run_id = ')
        ->then(Sql::value($runId)),
    );
  }
}
