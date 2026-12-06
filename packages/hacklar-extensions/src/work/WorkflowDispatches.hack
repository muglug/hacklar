namespace Lara;

use namespace HH\Lib\SecureRandom;
// The workflow transaction records an intent. A separate queue transaction
// stages the fixed delivery and its receipt together, before removing the intent.
abstract final class WorkflowDispatches {
    public static async function put(
        \Lara\Transaction $store,
        string $route,
        string $run,
        \Lara\QueueMessage $message,
    ): Awaitable<void> {
        $id = $message['id'];
        await \Lara\Writes::insert(
            $store,
            'lara_workflow_dispatches',
            vec[dict[
                'route' => self::routeKey($route),
                'id' => $id,
                'run_id' => $run,
                'name' => $message['name'],
                'payload' => \base64_encode($message['payload']),
                'available' => $message['at'],
                'queued_at' => $message['queued_at'] ?? null,
                'attempt_offset' => $message['offset'] ?? null,
            ]],
            dict['id' => $id],
        );
    }

    public static async function pending(
        \Lara\Executor $store,
        string $route,
        string $delivery,
    ): Awaitable<bool> {
        $query =
            \Lara\Sql::raw('SELECT id FROM lara_workflow_dispatches WHERE ')
                ->then(self::deliveryMatch(self::routeKey($route), $delivery));
        return (await $store->execute($query))['rows'] !== vec[];
    }

    public static async function forgetRun(
        \Lara\Transaction $store,
        string $run,
    ): Awaitable<void> {
        await $store->execute(
            \Lara\Sql::raw(
                'DELETE FROM lara_workflow_dispatches WHERE run_id = ',
            )
                ->then(\Lara\Sql::value($run)),
        );
    }

    public static async function relay(
        \Illuminate\Database\Connection $store,
        \Illuminate\Database\Connection $queue,
        string $route,
        (function(
            \Lara\Transaction,
            \Lara\QueueMessage,
        ): Awaitable<void>) $stage,
        int $limit = 8,
    ): Awaitable<int> {
        invariant($limit > 0, 'Workflow dispatch limit must be positive');
        $routeKey = self::routeKey($route);
        $query = \Lara\Sql::raw(
            'SELECT id, name, payload, available, queued_at, attempt_offset FROM lara_workflow_dispatches WHERE route = ',
        )->then(\Lara\Sql::value($routeKey))
            ->then(\Lara\Sql::raw(' ORDER BY available, id LIMIT '))
            ->then(\Lara\Sql::value($limit));
        $rows = (await $store->execute($query))['rows'];
        $count = 0;
        foreach ($rows as $row) {
            $message = self::message($row);
            $id = $message['id'];
            await self::publish($queue, $route, $message, $stage);
            $removed = await $store->execute(
                \Lara\Sql::raw('DELETE FROM lara_workflow_dispatches WHERE ')
                    ->then(self::deliveryMatch($routeKey, $id)),
            );
            $count += $removed['affected'];
        }
        return $count;
    }

    public static async function publish(
        \Illuminate\Database\Connection $queue,
        string $route,
        \Lara\QueueMessage $message,
        (function(
            \Lara\Transaction,
            \Lara\QueueMessage,
        ): Awaitable<void>) $stage,
    ): Awaitable<void> {
        $receipt = \hash('sha256', self::routeKey($route).$message['id'])
            as string;
        await $queue->transaction(
            $tx ==> self::stage($tx, $receipt, $message, $stage),
            1,
            $queue->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    private static async function stage(
        \Lara\Transaction $tx,
        string $receipt,
        \Lara\QueueMessage $message,
        (function(
            \Lara\Transaction,
            \Lara\QueueMessage,
        ): Awaitable<void>) $stage,
    ): Awaitable<void> {
        $candidate = SecureRandom\string(48, '0123456789abcdef');
        await \Lara\Writes::insert(
            $tx,
            'lara_workflow_dispatch_receipts',
            vec[dict['id' => $receipt, 'owner' => $candidate]],
            dict['id' => $receipt],
        );
        $query = \Lara\Sql::raw(
            'SELECT owner FROM lara_workflow_dispatch_receipts WHERE id = ',
        )
            ->then(\Lara\Sql::value($receipt));
        if ($tx->dialect() === \Lara\Dialect::MYSQL)
            $query = $query->then(\Lara\Sql::raw(' FOR UPDATE'));
        $row = (await $tx->execute($query))['rows'][0] ?? null;
        $owner = ($row['owner'] ?? null) as string;
        if ($owner === $candidate) await $stage($tx, $message);
    }

    private static function message(\Lara\RawRow $row): \Lara\QueueMessage {
        $payload = ($row['payload'] ?? null) as string;
        $message = shape(
            'id' => ($row['id'] ?? null) as string,
            'name' => ($row['name'] ?? null) as string,
            'payload' => \base64_decode($payload, true) as string,
            'at' => \Lara\Value::integer($row['available'] ?? null),
        );
        $queuedAt = $row['queued_at'] ?? null;
        if ($queuedAt is nonnull)
            $message['queued_at'] = \Lara\Value::integer($queuedAt);
        $offset = $row['attempt_offset'] ?? null;
        if ($offset is nonnull)
            $message['offset'] = \Lara\Value::integer($offset);
        return $message;
    }

    private static function routeKey(string $route): string {
        return \hash('sha256', $route) as string;
    }

    private static function deliveryMatch(
        string $route,
        string $delivery,
    ): \Lara\Sql {
        return \Lara\Sql::raw('route = ')->then(\Lara\Sql::value($route))
            ->then(\Lara\Sql::raw(' AND id = '))
            ->then(\Lara\Sql::value($delivery));
    }
}
