namespace Lara;

use namespace HH\Lib\C;
enum WorkflowResumeStatus: string {
    NOT_FOUND = 'not_found';
    QUEUED = 'queued';
    DUE = 'due';
}

type WorkflowTokenResume = shape(
    'status' => \Lara\WorkflowResumeStatus,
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

    private static function active(?\Lara\RawRow $run): bool {
        $state = $run['state'] ?? null;
        return $state is string && C\contains(self::ACTIVE_STATES, $state);
    }

    private static function current(
        \Lara\Transaction $tx,
        \Lara\Sql $query,
    ): \Lara\Sql {
        return $tx->dialect() === \Lara\Dialect::MYSQL
            ? $query->then(\Lara\Sql::raw(' FOR UPDATE'))
            : $query;
    }

    private static async function lockedOwner(
        \Lara\Transaction $tx,
        string $tokenId,
    ): Awaitable<?string> {
        $query = \Lara\Sql::raw(
            'SELECT run_id FROM lara_workflow_tokens WHERE token_id = ',
        )
            ->then(\Lara\Sql::value($tokenId));
        $rows = (await $tx->execute(self::current($tx, $query)))['rows'];
        return ($rows[0]['run_id'] ?? null) as ?string;
    }

    public static async function claim(
        \Lara\Transaction $tx,
        string $runId,
        string $token,
    ): Awaitable<void> {
        if (!self::active(await \Lara\WorkflowRuns::find($tx, $runId, true)))
            throw new \Lara\WorkflowCancelled();
        $id = self::tokenId($token);
        await \Lara\Writes::insert(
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
        if ($owner !== $runId) throw new \Lara\WorkflowTokenOwned($owner);
    }

    public static async function owner(
        \Lara\Executor $db,
        string $token,
    ): Awaitable<?string> {
        $query = \Lara\Sql::raw(
            'SELECT t.run_id FROM lara_workflow_tokens t JOIN lara_workflow_runs r ON r.id = t.run_id WHERE ',
        )->then(\Lara\Sql::inList('state', self::ACTIVE_STATES))
            ->then(\Lara\Sql::raw(' AND t.token_id = '))
            ->then(\Lara\Sql::value(self::tokenId($token)));
        $rows = (await $db->execute($query))['rows'];
        return ($rows[0]['run_id'] ?? null) as ?string;
    }

    public static async function waiting(
        \Lara\Executor $db,
        string $token,
    ): Awaitable<?string> {
        $query = \Lara\Sql::raw(
            'SELECT t.run_id FROM lara_workflow_tokens t JOIN lara_workflow_runs r ON r.id = t.run_id JOIN lara_workflow_waits w ON w.run_id = t.run_id AND w.wait_key = t.inbox_id WHERE ',
        )->then(\Lara\Sql::inList('state', self::ACTIVE_STATES))
            ->then(\Lara\Sql::raw(' AND w.kind = '))
            ->then(\Lara\Sql::value('token'))
            ->then(\Lara\Sql::raw(' AND t.token_id = '))
            ->then(\Lara\Sql::value(self::tokenId($token)))
            ->then(\Lara\Sql::raw(' LIMIT 1'));
        $rows = (await $db->execute($query))['rows'];
        return ($rows[0]['run_id'] ?? null) as ?string;
    }

    public static async function read(
        \Lara\Executor $db,
        string $runId,
        string $token,
        int $position,
        ?int $deadline = null,
    ): Awaitable<?string> {
        invariant($position >= 1, 'Workflow token values start at position 1');
        $query = \Lara\Sql::raw(
            'SELECT contents FROM lara_workflow_messages WHERE inbox_id = ',
        )->then(\Lara\Sql::value(self::key($runId, $token)))
            ->then(\Lara\Sql::raw(' AND position_no = '))
            ->then(\Lara\Sql::value($position));
        if ($deadline is nonnull)
            $query = $query->then(\Lara\Sql::raw(' AND received_at <= '))
                ->then(\Lara\Sql::value($deadline));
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
        ?\Lara\Transaction $tx = null,
    ): Awaitable<\Lara\WorkflowTokenResume> {
        $runId = await self::owner($tx ?? $db, $token);
        $notFound = shape(
            'status' => \Lara\WorkflowResumeStatus::NOT_FOUND,
            'run_id' => null,
        );
        if ($runId is null) return $notFound;
        $id = self::tokenId($token);
        $inbox = self::key($runId, $token);
        $stage = async (\Lara\Transaction $scope) ==> {
            // The run lock serializes delivery, wait registration and release.
            // Recheck ownership after taking it so an old link cannot cross runs.
            if (
                !self::active(
                    await \Lara\WorkflowRuns::find($scope, $runId, true),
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
            await \Lara\WorkflowRuns::requestWake(
                $scope,
                $runId,
                'token',
                $inbox,
                $position,
                $received,
            );
            $query = \Lara\Sql::raw(
                'SELECT run_id FROM lara_workflow_waits WHERE ready_at IS NOT NULL AND kind = ',
            )->then(\Lara\Sql::value('token'))
                ->then(\Lara\Sql::raw(' AND run_id = '))
                ->then(\Lara\Sql::value($runId))
                ->then(\Lara\Sql::raw(' AND wait_key = '))
                ->then(\Lara\Sql::value($inbox))
                ->then(\Lara\Sql::raw(' AND position_no <= '))
                ->then(\Lara\Sql::value($position))
                ->then(\Lara\Sql::raw(' LIMIT 1'));
            $ready = await $scope->execute(self::current($scope, $query));
            return shape(
                'status' => $ready['rows'] === vec[]
                    ? \Lara\WorkflowResumeStatus::QUEUED
                    : \Lara\WorkflowResumeStatus::DUE,
                'run_id' => $runId,
            );
        };
        if ($tx is nonnull) return await $tx->savepoint($stage);
        return await $db->transaction(
            $stage,
            1,
            $db->dialect() === \Lara\Dialect::SQLITE,
        );
    }

    private static async function append(
        \Lara\Transaction $tx,
        string $runId,
        string $inbox,
        string $encoded,
        ?string $requestKey,
    ): Awaitable<(int, int)> {
        if ($requestKey is nonnull)
            invariant($requestKey !== '', 'A workflow resume id is required');
        await \Lara\WorkflowRuns::owns($tx, $runId, 'token', $inbox);
        // Lock an existing sequence row. Locking a missing receipt or the end
        // of an empty inbox can deadlock with another token's first insert.
        $stream = \Lara\Sql::raw(' WHERE run_id = ')
            ->then(\Lara\Sql::value($runId))
            ->then(\Lara\Sql::raw(' AND kind = '))
            ->then(\Lara\Sql::value('token'))
            ->then(\Lara\Sql::raw(' AND data_key = '))
            ->then(\Lara\Sql::value($inbox));
        $sequence =
            \Lara\Sql::raw('SELECT token_position FROM lara_workflow_data')
                ->then($stream);
        $rows = (await $tx->execute(self::current($tx, $sequence)))['rows'];
        $last = \Lara\Value::integer($rows[0]['token_position'] ?? null);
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
        await \Lara\Writes::insert(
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
        $query = \Lara\Sql::raw(
            'SELECT position_no, received_at, contents FROM lara_workflow_messages WHERE inbox_id = ',
        )->then(\Lara\Sql::value($inbox))
            ->then(\Lara\Sql::raw(' AND request_key = '))
            ->then(\Lara\Sql::value($hash));
        $rows = (await $tx->execute(self::current($tx, $query)))['rows'];
        $receipt = $rows[0] ?? null;
        invariant($receipt is nonnull, 'Workflow resume receipt is missing');
        invariant(
            ($receipt['contents'] ?? null) === $encoded,
            'Workflow resume id already used with different contents',
        );
        $position = \Lara\Value::integer($receipt['position_no'] ?? null);
        if ($position === $next)
            await $tx->execute(
                \Lara\Sql::raw(
                    'UPDATE lara_workflow_data SET token_position = ',
                )
                    ->then(\Lara\Sql::value($next))
                    ->then($stream),
            );
        return tuple(
            $position,
            \Lara\Value::integer($receipt['received_at'] ?? null),
        );
    }

    public static async function release(
        \Lara\Transaction $tx,
        string $runId,
        bool $discardValues,
    ): Awaitable<void> {
        $match =
            \Lara\Sql::raw(' WHERE run_id = ')->then(\Lara\Sql::value($runId));
        if ($discardValues) {
            $onlyTokens = $match->then(\Lara\Sql::raw(' AND kind = '))
                ->then(\Lara\Sql::value('token'));
            await $tx->execute(
                \Lara\Sql::raw(
                    'DELETE FROM lara_workflow_messages WHERE inbox_id IN (SELECT data_key FROM lara_workflow_data',
                )->then($onlyTokens)
                    ->then(\Lara\Sql::raw(')')),
            );
            await $tx->execute(
                \Lara\Sql::raw('DELETE FROM lara_workflow_data')->then(
                    $onlyTokens,
                ),
            );
        }
        await $tx->execute(
            \Lara\Sql::raw('DELETE FROM lara_workflow_tokens')->then($match),
        );
    }
}
