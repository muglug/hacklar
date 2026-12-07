namespace Laravel\Workflow;

abstract final class WorkflowStarts {
    public static async function reserve(
        \Hacklar\Transaction $tx,
        string $key,
        string $candidate,
    ): Awaitable<string> {
        invariant($key !== '', 'An active workflow start key is required');
        $id = \Hacklar\Sql::value(
            \hash('sha256', "workflow-active-start\0".$key) as string,
        );
        $mysql = $tx->dialect() === \Hacklar\Dialect::MYSQL;
        await $tx->execute(
            \Hacklar\Sql::raw(
                'INSERT INTO lara_workflow_starts (start_id, run_id) VALUES (',
            )
                ->then($id)
                ->then(\Hacklar\Sql::raw(', '))
                ->then(\Hacklar\Sql::value($candidate))
                ->then(\Hacklar\Sql::raw(')'))
                ->then(
                    $mysql
                        ? \Hacklar\Sql::raw(
                            ' ON DUPLICATE KEY UPDATE start_id = start_id',
                        )
                        : \Hacklar\Sql::raw(
                            ' ON CONFLICT(start_id) DO NOTHING',
                        ),
                ),
        );
        $query = \Hacklar\Sql::raw(
            'SELECT run_id FROM lara_workflow_starts WHERE start_id = ',
        )
            ->then($id);
        if ($mysql) $query = $query->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        $rows = (await $tx->execute($query))['rows'];
        $owner = ($rows[0]['run_id'] ?? null) as ?string;
        invariant(
            $owner is nonnull,
            'Workflow start run already has a reservation',
        );
        return $owner;
    }

    public static async function release(
        \Hacklar\Transaction $tx,
        string $runId,
    ): Awaitable<void> {
        await $tx->execute(
            \Hacklar\Sql::raw(
                'DELETE FROM lara_workflow_starts WHERE run_id = ',
            )
                ->then(\Hacklar\Sql::value($runId)),
        );
    }
}
