namespace Laravel\Workflow;

final class WorkflowInbox {
    private string $key;
    private int $timedReads = 0;
    private int $position = 0;
    private ?\Hacklar\SerialQueue $driverReads = null;
    public function __construct(
        private \Illuminate\Database\Connection $db,
        private string $runId,
        private string $name,
        private ?int $expectedRetry = null,
        private ?\Laravel\Workflow\WorkflowLease $lease = null,
        private bool $tracked = false,
        private ?\Laravel\Workflow\WorkflowDriverScope $driverScope = null,
    ) {
        $this->key = \hash('sha256', $runId."\0".$name) as string;
    }

    // Lock the run before allocating a position. Concurrent publishers see the
    // same order when replaying and a redelivery with the same key stays put.
    public async function deliver(
        string $requestKey,
        string $contents,
    ): Awaitable<void> {
        invariant($requestKey !== '', 'A message id is required');
        $scope = $this->driverScope;
        if ($scope is nonnull) {
            await $scope->deliver('inbox', $this->name, $contents, $requestKey);
            return;
        }
        await $this->db->transaction(
            async $tx ==> {
                $run = await \Laravel\Workflow\WorkflowRuns::find(
                    $tx,
                    $this->runId,
                    true,
                );
                invariant($run is nonnull, 'Unknown workflow run');
                if (
                    $this->expectedRetry is nonnull &&
                    \Hacklar\Value::integer($run['retry_count'] ?? null) !==
                        $this->expectedRetry
                )
                    throw new \Laravel\Workflow\WorkflowCancelled();
                $lease = $this->lease;
                if ($lease is nonnull) await $lease->check($tx);
                await \Laravel\Workflow\WorkflowRuns::owns(
                    $tx,
                    $this->runId,
                    'inbox',
                    $this->key,
                );
                $hash = \hash('sha256', $requestKey) as string;
                $query = \Hacklar\Sql::raw(
                    'SELECT contents FROM lara_workflow_messages WHERE inbox_id = ',
                )->then(\Hacklar\Sql::value($this->key))
                    ->then(\Hacklar\Sql::raw(' AND request_key = '))
                    ->then(\Hacklar\Sql::value($hash));
                $previous = (await $tx->execute($query))['rows'][0] ?? null;
                if ($previous is nonnull) {
                    invariant(
                        ($previous['contents'] ?? null) === $contents,
                        'Message id already used with different contents',
                    );
                    return;
                }
                $state = $run['state'] ?? null;
                invariant(
                    $state === 'running' ||
                        $state === 'queued' ||
                        $state === 'waiting',
                    'Workflow is closed',
                );
                $row = (
                    await $tx->execute(
                        \Hacklar\Sql::raw(
                            'SELECT MAX(position_no) AS last_no FROM lara_workflow_messages WHERE inbox_id = ',
                        )->then(\Hacklar\Sql::value($this->key)),
                    )
                )['rows'][0] ??
                    null;
                $position = \Hacklar\Value::integer($row['last_no'] ?? 0) + 1;
                $received = \time();
                await \Hacklar\Writes::insert(
                    $tx,
                    'lara_workflow_messages',
                    vec[
                        dict[
                            'inbox_id' => $this->key,
                            'position_no' => $position,
                            'request_key' => $hash,
                            'contents' => $contents,
                            'received_at' => $received,
                        ],
                    ],
                );
                await \Laravel\Workflow\WorkflowRuns::requestWake(
                    $tx,
                    $this->runId,
                    'inbox',
                    $this->key,
                    $position,
                    $received,
                );
                if ($lease is nonnull) await $lease->check($tx);
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
    }

    // A workflow constructs its inbox again on every replay and reads from the
    // beginning. Only successful reads advance the in-memory cursor.
    public async function nextWithin(int $seconds): Awaitable<?string> {
        $scope = $this->driverScope;
        if ($scope is nonnull) return await $this->nextDriver($scope, $seconds);
        $workflow = new \Laravel\Workflow\Workflow(
            $this->db,
            $this->runId,
            true,
            $this->expectedRetry,
            null,
            $this->lease,
        );
        $result = await $workflow->timedRead(
            $this->key.':'.(string)$this->timedReads,
            $seconds,
            async ($tx, $until) ==> {
                $row = (
                    await $tx->execute(
                        $this->query()
                            ->then(\Hacklar\Sql::raw(' AND received_at <= '))
                            ->then(\Hacklar\Sql::value($until)),
                    )
                )['rows'][0] ??
                    null;
                return ($row['contents'] ?? null) as ?string;
            },
            $this->wait(),
        );
        $this->timedReads++;
        if ($result is nonnull) $this->position++;
        return $result;
    }
    private function query(): \Hacklar\Sql {
        return \Hacklar\Sql::raw(
            'SELECT contents FROM lara_workflow_messages WHERE inbox_id = ',
        )
            ->then(\Hacklar\Sql::value($this->key))
            ->then(\Hacklar\Sql::raw(' AND position_no = '))
            ->then(\Hacklar\Sql::value($this->position + 1));
    }
    public async function next(): Awaitable<string> {
        $scope = $this->driverScope;
        if ($scope is nonnull)
            return (await $this->nextDriver($scope, null)) as string;
        $query = $this->query();
        // Read under the same run lock used by cancellation and delivery.
        $result = await $this->db->transaction(
            async $tx ==> {
                await \Laravel\Workflow\WorkflowRuns::checkContext(
                    $tx,
                    $this->runId,
                    $this->expectedRetry,
                    $this->lease,
                    $this->tracked,
                );
                return await $tx->execute($query);
            },
            1,
            $this->db->dialect() === \Hacklar\Dialect::SQLITE,
        );
        $row = $result['rows'][0] ?? null;
        if ($row is null)
            throw new \Laravel\Workflow\WorkflowSuspended(
                \time() + 5,
                vec[$this->wait()],
            );
        $this->position++;
        return ($row['contents'] ?? null) as string;
    }

    private function nextDriver(
        \Laravel\Workflow\WorkflowDriverScope $scope,
        ?int $seconds,
    ): Awaitable<?string> {
        $queue = $this->driverReads ?? new \Hacklar\SerialQueue();
        $this->driverReads = $queue;
        return $queue->run(async () ==> {
            $wait = $this->wait();
            if ($seconds is null) {
                $result = await $scope->wait($wait);
            } else {
                $result = await $scope->waitWithin(
                    $this->key.':'.(string)$this->timedReads,
                    $seconds,
                    $wait,
                );
                $this->timedReads++;
            }
            if ($result is nonnull) $this->position++;
            return $result;
        });
    }

    private function wait(): \Laravel\Workflow\WorkflowWait {
        return shape(
            'kind' => 'inbox',
            'key' => $this->key,
            'name' => $this->name,
            'position' => $this->position + 1,
        );
    }
}
