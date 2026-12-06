namespace Lara;
abstract final class WorkflowStarts {
    public static async function reserve(
        \Lara\Transaction $tx,
        string $key,
        string $candidate,
    ): Awaitable<string> {
        invariant($key !== '', 'An active workflow start key is required');
        $id = \Lara\Sql::value(
            \hash('sha256', "workflow-active-start\0".$key) as string,
        );
        $mysql = $tx->dialect() === \Lara\Dialect::MYSQL;
        await $tx->execute(
            \Lara\Sql::raw(
                'INSERT INTO lara_workflow_starts (start_id, run_id) VALUES (',
            )
                ->then($id)
                ->then(\Lara\Sql::raw(', '))
                ->then(\Lara\Sql::value($candidate))
                ->then(\Lara\Sql::raw(')'))
                ->then(
                    $mysql
                        ? \Lara\Sql::raw(
                            ' ON DUPLICATE KEY UPDATE start_id = start_id',
                        )
                        : \Lara\Sql::raw(' ON CONFLICT(start_id) DO NOTHING'),
                ),
        );
        $query = \Lara\Sql::raw(
            'SELECT run_id FROM lara_workflow_starts WHERE start_id = ',
        )
            ->then($id);
        if ($mysql) $query = $query->then(\Lara\Sql::raw(' FOR UPDATE'));
        $rows = (await $tx->execute($query))['rows'];
        $owner = ($rows[0]['run_id'] ?? null) as ?string;
        invariant(
            $owner is nonnull,
            'Workflow start run already has a reservation',
        );
        return $owner;
    }

    public static async function release(
        \Lara\Transaction $tx,
        string $runId,
    ): Awaitable<void> {
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_workflow_starts WHERE run_id = ')
                ->then(\Lara\Sql::value($runId)),
        );
    }
}
