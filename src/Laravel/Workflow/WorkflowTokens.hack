namespace Laravel\Workflow;

use namespace HH\Lib\C;
enum WorkflowResumeStatus: string {
    NOT_FOUND = 'not_found';
    QUEUED = 'queued';
    DUE = 'due';
}

type WorkflowTokenResume = shape(
    'status' => \Laravel\Workflow\WorkflowResumeStatus,
    'run_id' => ?string,
);

final class WorkflowTokenOwned extends \RuntimeException {
    public function __construct(public string $ownerId) {
        parent::__construct('Workflow token is owned by run '.$ownerId);
    }
}

abstract final class WorkflowTokens {
    const vec<string> ACTIVE_STATES = vec[
        'queued',
        'running',
        'waiting',
        'retrying',
    ];

    public static function key(string $runId, string $token): string {
        return \hash(
            'sha256',
            "\0workflow-token\0".$runId."\0".self::tokenId($token),
        ) as string;
    }

    private static function tokenId(string $token): string {
        invariant($token !== '', 'A workflow token is required');
        return \hash('sha256', $token) as string;
    }

    private static function active(?\Hacklar\RawRow $run): bool {
        $state = $run['state'] ?? null;
        return $state is string && C\contains(self::ACTIVE_STATES, $state);
    }

    private static function current(
        \Hacklar\Transaction $tx,
        \Hacklar\Sql $query,
    ): \Hacklar\Sql {
        return $tx->dialect() === \Hacklar\Dialect::MYSQL
            ? $query->then(\Hacklar\Sql::raw(' FOR UPDATE'))
            : $query;
    }

    private static async function lockedOwner(
        \Hacklar\Transaction $tx,
        string $tokenId,
    ): Awaitable<?string> {
        $query = \Hacklar\Sql::raw(
            'SELECT run_id FROM lara_workflow_tokens WHERE token_id = ',
        )
            ->then(\Hacklar\Sql::value($tokenId));
        $rows = (await $tx->execute(self::current($tx, $query)))['rows'];
        return ($rows[0]['run_id'] ?? null) as ?string;
    }

    public static async function claim(
        \Hacklar\Transaction $tx,
        string $runId,
        string $token,
    ): Awaitable<void> {
        if (
            !self::active(
                await \Laravel\Workflow\WorkflowRuns::find($tx, $runId, true),
            )
        )
            throw new \Laravel\Workflow\WorkflowCancelled();
        $id = self::tokenId($token);
        await \Hacklar\Writes::insert(
            $tx,
            'lara_workflow_tokens',
            vec[dict[
                'token_id' => $id,
                'run_id' => $runId,
                'inbox_id' => self::key($runId, $token),
            ]],
            dict['token_id' => $id],
        );
        $owner = await self::lockedOwner($tx, $id);
        invariant($owner is nonnull, 'Workflow token claim disappeared');
        if ($owner !== $runId)
            throw new \Laravel\Workflow\WorkflowTokenOwned($owner);
    }

    public static async function owner(
        \Hacklar\Executor $db,
        string $token,
    ): Awaitable<?string> {
        $query = \Hacklar\Sql::raw(
            'SELECT t.run_id FROM lara_workflow_tokens t JOIN lara_workflow_runs r ON r.id = t.run_id WHERE ',
        )->then(\Hacklar\Sql::inList('state', self::ACTIVE_STATES))
            ->then(\Hacklar\Sql::raw(' AND t.token_id = '))
            ->then(\Hacklar\Sql::value(self::tokenId($token)));
        $rows = (await $db->execute($query))['rows'];
        return ($rows[0]['run_id'] ?? null) as ?string;
    }

    public static async function waiting(
        \Hacklar\Executor $db,
        string $token,
    ): Awaitable<?string> {
        $query = \Hacklar\Sql::raw(
            'SELECT t.run_id FROM lara_workflow_tokens t JOIN lara_workflow_runs r ON r.id = t.run_id JOIN lara_workflow_waits w ON w.run_id = t.run_id AND w.wait_key = t.inbox_id WHERE ',
        )->then(\Hacklar\Sql::inList('state', self::ACTIVE_STATES))
            ->then(\Hacklar\Sql::raw(' AND w.kind = '))
            ->then(\Hacklar\Sql::value('token'))
            ->then(\Hacklar\Sql::raw(' AND t.token_id = '))
            ->then(\Hacklar\Sql::value(self::tokenId($token)))
            ->then(\Hacklar\Sql::raw(' LIMIT 1'));
        $rows = (await $db->execute($query))['rows'];
        return ($rows[0]['run_id'] ?? null) as ?string;
    }

    public static async function read(
        \Hacklar\Executor $db,
        string $runId,
        string $token,
        int $position,
        ?int $deadline = null,
    ): Awaitable<?string> {
        invariant($position >= 1, 'Workflow token values start at position 1');
        $query = \Hacklar\Sql::raw(
            'SELECT contents FROM lara_workflow_messages WHERE inbox_id = ',
        )->then(\Hacklar\Sql::value(self::key($runId, $token)))
            ->then(\Hacklar\Sql::raw(' AND position_no = '))
            ->then(\Hacklar\Sql::value($position));
        if ($deadline is nonnull)
            $query = $query->then(\Hacklar\Sql::raw(' AND received_at <= '))
                ->then(\Hacklar\Sql::value($deadline));
        $rows = (await $db->execute($query))['rows'];
        $encoded = ($rows[0]['contents'] ?? null) as ?string;
        return
            $encoded is null ? null : \base64_decode($encoded, true) as string;
    }

    public static async function resume(
        \Illuminate\Database\Connection $db,
        string $token,
        string $value,
        ?string $requestKey = null,
        ?string $expectedOwner = null,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<\Laravel\Workflow\WorkflowTokenResume> {
        $runId = await self::owner($tx ?? $db, $token);
        $notFound = shape(
            'status' => \Laravel\Workflow\WorkflowResumeStatus::NOT_FOUND,
            'run_id' => null,
        );
        if ($runId is null) return $notFound;
        $id = self::tokenId($token);
        $inbox = self::key($runId, $token);
        $stage = async (\Hacklar\Transaction $scope) ==> {
            // The run lock serializes delivery, wait registration and release.
            // Recheck ownership after taking it so an old link cannot cross runs.
            if (
                !self::active(
                    await \Laravel\Workflow\WorkflowRuns::find(
                        $scope,
                        $runId,
                        true,
                    ),
                )
            )
                return $notFound;
            $current = await self::lockedOwner($scope, $id);
            if (
                $current !== $runId ||
                ($expectedOwner is nonnull && $expectedOwner !== $runId)
            ) return $notFound;
            list($position, $received) = await self::append(
                $scope,
                $runId,
                $inbox,
                \base64_encode($value),
                $requestKey,
            );
            await \Laravel\Workflow\WorkflowRuns::requestWake(
                $scope,
                $runId,
                'token',
                $inbox,
                $position,
                $received,
            );
            $query = \Hacklar\Sql::raw(
                'SELECT run_id FROM lara_workflow_waits WHERE ready_at IS NOT NULL AND kind = ',
            )->then(\Hacklar\Sql::value('token'))
                ->then(\Hacklar\Sql::raw(' AND run_id = '))
                ->then(\Hacklar\Sql::value($runId))
                ->then(\Hacklar\Sql::raw(' AND wait_key = '))
                ->then(\Hacklar\Sql::value($inbox))
                ->then(\Hacklar\Sql::raw(' AND position_no <= '))
                ->then(\Hacklar\Sql::value($position))
                ->then(\Hacklar\Sql::raw(' LIMIT 1'));
            $ready = await $scope->execute(self::current($scope, $query));
            return shape(
                'status' => $ready['rows'] === vec[]
                    ? \Laravel\Workflow\WorkflowResumeStatus::QUEUED
                    : \Laravel\Workflow\WorkflowResumeStatus::DUE,
                'run_id' => $runId,
            );
        };
        if ($tx is nonnull) return await $tx->savepoint($stage);
        return await $db->transaction(
            $stage,
            1,
            $db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    private static async function append(
        \Hacklar\Transaction $tx,
        string $runId,
        string $inbox,
        string $encoded,
        ?string $requestKey,
    ): Awaitable<(int, int)> {
        if ($requestKey is nonnull)
            invariant($requestKey !== '', 'A workflow resume id is required');
        await \Laravel\Workflow\WorkflowRuns::owns(
            $tx,
            $runId,
            'token',
            $inbox,
        );
        // Lock an existing sequence row. Locking a missing receipt or the end
        // of an empty inbox can deadlock with another token's first insert.
        $stream = \Hacklar\Sql::raw(' WHERE run_id = ')
            ->then(\Hacklar\Sql::value($runId))
            ->then(\Hacklar\Sql::raw(' AND kind = '))
            ->then(\Hacklar\Sql::value('token'))
            ->then(\Hacklar\Sql::raw(' AND data_key = '))
            ->then(\Hacklar\Sql::value($inbox));
        $sequence =
            \Hacklar\Sql::raw('SELECT token_position FROM lara_workflow_data')
                ->then($stream);
        $rows = (await $tx->execute(self::current($tx, $sequence)))['rows'];
        $last = \Hacklar\Value::integer($rows[0]['token_position'] ?? null);
        invariant(
            $last < \PHP_INT_MAX,
            'Workflow token positions are exhausted',
        );
        $next = $last + 1;
        $hash = \hash(
            'sha256',
            $requestKey is null
                ? 'number:'.(string)$next
                : 'request:'.$requestKey,
        ) as string;
        await \Hacklar\Writes::insert(
            $tx,
            'lara_workflow_messages',
            vec[dict[
                'inbox_id' => $inbox,
                'position_no' => $next,
                'request_key' => $hash,
                'contents' => $encoded,
                'received_at' => \time(),
            ]],
            dict['inbox_id' => $inbox],
        );
        $query = \Hacklar\Sql::raw(
            'SELECT position_no, received_at, contents FROM lara_workflow_messages WHERE inbox_id = ',
        )->then(\Hacklar\Sql::value($inbox))
            ->then(\Hacklar\Sql::raw(' AND request_key = '))
            ->then(\Hacklar\Sql::value($hash));
        $rows = (await $tx->execute(self::current($tx, $query)))['rows'];
        $receipt = $rows[0] ?? null;
        invariant($receipt is nonnull, 'Workflow resume receipt is missing');
        invariant(
            ($receipt['contents'] ?? null) === $encoded,
            'Workflow resume id already used with different contents',
        );
        $position = \Hacklar\Value::integer($receipt['position_no'] ?? null);
        if ($position === $next)
            await $tx->execute(
                \Hacklar\Sql::raw(
                    'UPDATE lara_workflow_data SET token_position = ',
                )
                    ->then(\Hacklar\Sql::value($next))
                    ->then($stream),
            );
        return tuple(
            $position,
            \Hacklar\Value::integer($receipt['received_at'] ?? null),
        );
    }

    public static async function release(
        \Hacklar\Transaction $tx,
        string $runId,
        bool $discardValues,
    ): Awaitable<void> {
        $match = \Hacklar\Sql::raw(' WHERE run_id = ')->then(
            \Hacklar\Sql::value($runId),
        );
        if ($discardValues) {
            $onlyTokens = $match->then(\Hacklar\Sql::raw(' AND kind = '))
                ->then(\Hacklar\Sql::value('token'));
            await $tx->execute(
                \Hacklar\Sql::raw(
                    'DELETE FROM lara_workflow_messages WHERE inbox_id IN (SELECT data_key FROM lara_workflow_data',
                )->then($onlyTokens)
                    ->then(\Hacklar\Sql::raw(')')),
            );
            await $tx->execute(
                \Hacklar\Sql::raw('DELETE FROM lara_workflow_data')->then(
                    $onlyTokens,
                ),
            );
        }
        await $tx->execute(
            \Hacklar\Sql::raw('DELETE FROM lara_workflow_tokens')->then($match),
        );
    }
}
