namespace Laravel\Workflow;

use namespace HH\Lib\SecureRandom;
// The workflow transaction records an intent. A separate queue transaction
// stages the fixed delivery and its receipt together, before removing the intent.
abstract final class WorkflowDispatches {
    public static async function put(
        \Hacklar\Transaction $store,
        string $route,
        string $run,
        \Hacklar\QueueMessage $message,
    ): Awaitable<void> {
        $id = $message['id'];
        await \Hacklar\Writes::insert(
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
        \Hacklar\Executor $store,
        string $route,
        string $delivery,
    ): Awaitable<bool> {
        $query =
            \Hacklar\Sql::raw('SELECT id FROM lara_workflow_dispatches WHERE ')
                ->then(self::deliveryMatch(self::routeKey($route), $delivery));
        return (await $store->execute($query))['rows'] !== vec[];
    }

    public static async function forgetRun(
        \Hacklar\Transaction $store,
        string $run,
    ): Awaitable<void> {
        await $store->execute(
            \Hacklar\Sql::raw(
                'DELETE FROM lara_workflow_dispatches WHERE run_id = ',
            )
                ->then(\Hacklar\Sql::value($run)),
        );
    }

    public static async function relay(
        \Illuminate\Database\Connection $store,
        \Illuminate\Database\Connection $queue,
        string $route,
        (function(
            \Hacklar\Transaction,
            \Hacklar\QueueMessage,
        ): Awaitable<void>) $stage,
        int $limit = 8,
    ): Awaitable<int> {
        invariant($limit > 0, 'Workflow dispatch limit must be positive');
        $routeKey = self::routeKey($route);
        $query = \Hacklar\Sql::raw(
            'SELECT id, name, payload, available, queued_at, attempt_offset FROM lara_workflow_dispatches WHERE route = ',
        )->then(\Hacklar\Sql::value($routeKey))
            ->then(\Hacklar\Sql::raw(' ORDER BY available, id LIMIT '))
            ->then(\Hacklar\Sql::value($limit));
        $rows = (await $store->execute($query))['rows'];
        $count = 0;
        foreach ($rows as $row) {
            $message = self::message($row);
            $id = $message['id'];
            await self::publish($queue, $route, $message, $stage);
            $removed = await $store->execute(
                \Hacklar\Sql::raw('DELETE FROM lara_workflow_dispatches WHERE ')
                    ->then(self::deliveryMatch($routeKey, $id)),
            );
            $count += $removed['affected'];
        }
        return $count;
    }

    public static async function publish(
        \Illuminate\Database\Connection $queue,
        string $route,
        \Hacklar\QueueMessage $message,
        (function(
            \Hacklar\Transaction,
            \Hacklar\QueueMessage,
        ): Awaitable<void>) $stage,
    ): Awaitable<void> {
        $receipt = \hash('sha256', self::routeKey($route).$message['id'])
            as string;
        await $queue->transaction(
            $tx ==> self::stage($tx, $receipt, $message, $stage),
            1,
            $queue->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private static async function stage(
        \Hacklar\Transaction $tx,
        string $receipt,
        \Hacklar\QueueMessage $message,
        (function(
            \Hacklar\Transaction,
            \Hacklar\QueueMessage,
        ): Awaitable<void>) $stage,
    ): Awaitable<void> {
        $candidate = SecureRandom\string(48, '0123456789abcdef');
        await \Hacklar\Writes::insert(
            $tx,
            'lara_workflow_dispatch_receipts',
            vec[dict['id' => $receipt, 'owner' => $candidate]],
            dict['id' => $receipt],
        );
        $query = \Hacklar\Sql::raw(
            'SELECT owner FROM lara_workflow_dispatch_receipts WHERE id = ',
        )
            ->then(\Hacklar\Sql::value($receipt));
        if ($tx->dialect() === \Hacklar\Dialect::MYSQL)
            $query = $query->then(\Hacklar\Sql::raw(' FOR UPDATE'));
        $row = (await $tx->execute($query))['rows'][0] ?? null;
        $owner = ($row['owner'] ?? null) as string;
        if ($owner === $candidate) await $stage($tx, $message);
    }

    private static function message(
        \HackCompat\RawRow $row,
    ): \Hacklar\QueueMessage {
        $payload = ($row['payload'] ?? null) as string;
        $message = shape(
            'id' => ($row['id'] ?? null) as string,
            'name' => ($row['name'] ?? null) as string,
            'payload' => \base64_decode($payload, true) as string,
            'at' => \Hacklar\Value::integer($row['available'] ?? null),
        );
        $queuedAt = $row['queued_at'] ?? null;
        if ($queuedAt is nonnull)
            $message['queued_at'] = \Hacklar\Value::integer($queuedAt);
        $offset = $row['attempt_offset'] ?? null;
        if ($offset is nonnull)
            $message['offset'] = \Hacklar\Value::integer($offset);
        return $message;
    }

    private static function routeKey(string $route): string {
        return \hash('sha256', $route) as string;
    }

    private static function deliveryMatch(
        string $route,
        string $delivery,
    ): \Hacklar\Sql {
        return \Hacklar\Sql::raw('route = ')->then(\Hacklar\Sql::value($route))
            ->then(\Hacklar\Sql::raw(' AND id = '))
            ->then(\Hacklar\Sql::value($delivery));
    }
}
