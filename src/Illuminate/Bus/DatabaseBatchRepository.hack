namespace Illuminate\Bus;

use namespace HH\Lib\{Keyset, Vec};
use type Hacklar\{Comparison, Dialect, Sql};
use type Illuminate\Database\Connection;

/**
 * Laravel's database batch repository, over the job_batches table that
 * Laravel's batches migration creates (example/migrations/052_job_batches).
 * Statements are raw SQL through Hacklar\Sql where Laravel uses the query
 * builder. Laravel stores the options with PHP's serialize() (base64 on
 * PostgreSQL) so they can hold closures; here they are JSON, since batch
 * callbacks are registered names (see Batch), and unreadable options read
 * as empty, as Laravel's unserialize failures do. The atomic updates lock
 * the row with SELECT ... FOR UPDATE on MySQL and BEGIN IMMEDIATE on
 * SQLite. The prune methods delete in one statement where Laravel deletes
 * 1000 rows at a time, since SQLite has no DELETE ... LIMIT.
 */
final class DatabaseBatchRepository implements PrunableBatchRepository {
    // Create a new batch repository instance.
    public function __construct(
        protected BatchFactory $factory,
        protected Connection $connection,
        protected string $table,
    ) {}

    // Retrieve a list of batches.
    public async function get(
        int $limit = 50,
        ?string $before = null,
    ): Awaitable<vec<Batch>> {
        $query =
            Sql::raw('SELECT * FROM ')->then(Sql::identifier($this->table));
        if ($before is nonnull)
            $query = $query->then(Sql::raw(' WHERE '))
                ->then(Sql::compare('id', Comparison::LT, $before));
        $rows = (
            await $this->connection->execute(
                $query->then(Sql::raw(' ORDER BY id DESC LIMIT '))
                    ->then(Sql::integer($limit)),
            )
        )['rows'];
        return Vec\map($rows, $row ==> $this->toBatch($row));
    }

    // Retrieve information about an existing batch.
    public async function find(string $batchId): Awaitable<?Batch> {
        $row = (
            await $this->connection->execute(
                Sql::raw('SELECT * FROM ')->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE '))
                    ->then(Sql::compare('id', Comparison::EQ, $batchId)),
            )
        )['rows'][0] ??
            null;
        return $row is null ? null : $this->toBatch($row);
    }

    // Store a new pending batch.
    public async function store(PendingBatch $batch): Awaitable<Batch> {
        $id = \Illuminate\Support\Str::orderedUuid();

        await \Hacklar\Writes::insert(
            $this->connection,
            $this->table,
            vec[dict[
                'id' => $id,
                'name' => $batch->name,
                'total_jobs' => 0,
                'pending_jobs' => 0,
                'failed_jobs' => 0,
                'failed_job_ids' => '[]',
                'options' => $this->serialize($batch->options),
                'created_at' => \time(),
                'cancelled_at' => null,
                'finished_at' => null,
            ]],
        );

        $stored = await $this->find($id);
        invariant($stored is nonnull, 'The stored batch was not found');
        return $stored;
    }

    // Increment the total number of jobs within the batch.
    public async function incrementTotalJobs(
        string $batchId,
        int $amount,
    ): Awaitable<void> {
        await $this->connection->execute(
            Sql::raw('UPDATE ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' SET total_jobs = total_jobs + '))
                ->then(Sql::value($amount))
                ->then(Sql::raw(', pending_jobs = pending_jobs + '))
                ->then(Sql::value($amount))
                ->then(Sql::raw(', finished_at = NULL WHERE '))
                ->then(Sql::compare('id', Comparison::EQ, $batchId)),
        );
    }

    // Decrement the total number of pending jobs for the batch.
    public async function decrementPendingJobs(
        string $batchId,
        string $jobId,
    ): Awaitable<UpdatedBatchJobCounts> {
        $values = await $this->updateAtomicValues(
            $batchId,
            $batch ==> shape(
                'pending_jobs' =>
                    \Hacklar\Value::integer($batch['pending_jobs'] ?? 0) - 1,
                'failed_jobs' =>
                    \Hacklar\Value::integer($batch['failed_jobs'] ?? 0),
                'failed_job_ids' => Vec\filter(
                    self::jobIds($batch['failed_job_ids'] ?? null),
                    $failed ==> $failed !== $jobId,
                ),
            ),
        );

        return new UpdatedBatchJobCounts(
            $values['pending_jobs'] ?? 0,
            $values['failed_jobs'] ?? 0,
        );
    }

    // Increment the total number of failed jobs for the batch.
    public async function incrementFailedJobs(
        string $batchId,
        string $jobId,
    ): Awaitable<UpdatedBatchJobCounts> {
        $values = await $this->updateAtomicValues(
            $batchId,
            $batch ==> shape(
                'pending_jobs' =>
                    \Hacklar\Value::integer($batch['pending_jobs'] ?? 0),
                'failed_jobs' =>
                    \Hacklar\Value::integer($batch['failed_jobs'] ?? 0) + 1,
                'failed_job_ids' => vec(Keyset\keys(Keyset\union(
                    keyset(self::jobIds($batch['failed_job_ids'] ?? null)),
                    keyset[$jobId],
                ))),
            ),
        );

        return new UpdatedBatchJobCounts(
            $values['pending_jobs'] ?? 0,
            $values['failed_jobs'] ?? 0,
        );
    }

    /**
     * Update an atomic value within the batch. The callback receives the
     * locked row and returns the new counts; an absent batch yields no
     * values, as Laravel's returns an empty array.
     */
    protected function updateAtomicValues(
        string $batchId,
        (function(\HackCompat\RawRow): BatchCounts) $callback,
    ): Awaitable<shape(?'pending_jobs' => int, ?'failed_jobs' => int)> {
        return $this->connection->transaction(
            async (\Hacklar\Transaction $tx) ==> {
                $select = Sql::raw('SELECT * FROM ')
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE '))
                    ->then(Sql::compare('id', Comparison::EQ, $batchId));
                if ($tx->dialect() === Dialect::MYSQL)
                    $select = $select->then(Sql::raw(' FOR UPDATE'));
                $batch = (await $tx->execute($select))['rows'][0] ?? null;
                if ($batch is null) return shape();

                $values = $callback($batch);
                await $tx->execute(
                    Sql::raw('UPDATE ')->then(Sql::identifier($this->table))
                        ->then(Sql::raw(' SET pending_jobs = '))
                        ->then(Sql::value($values['pending_jobs']))
                        ->then(Sql::raw(', failed_jobs = '))
                        ->then(Sql::value($values['failed_jobs']))
                        ->then(Sql::raw(', failed_job_ids = '))
                        ->then(Sql::value(
                            \Hacklar\QueuedCommand::encodeJson(
                                $values['failed_job_ids'],
                            ),
                        ))
                        ->then(Sql::raw(' WHERE '))
                        ->then(Sql::compare('id', Comparison::EQ, $batchId)),
                );
                return shape(
                    'pending_jobs' => $values['pending_jobs'],
                    'failed_jobs' => $values['failed_jobs'],
                );
            },
            1,
            $this->connection->dialect() === Dialect::SQLITE,
        );
    }

    // Mark the batch that has the given ID as finished.
    public async function markAsFinished(string $batchId): Awaitable<void> {
        await $this->connection->execute(
            Sql::raw('UPDATE ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' SET finished_at = '))
                ->then(Sql::value(\time()))
                ->then(Sql::raw(' WHERE '))
                ->then(Sql::compare('id', Comparison::EQ, $batchId)),
        );
    }

    // Cancel the batch that has the given ID.
    public async function cancel(string $batchId): Awaitable<void> {
        $now = \time();
        await $this->connection->execute(
            Sql::raw('UPDATE ')->then(Sql::identifier($this->table))
                ->then(Sql::raw(' SET cancelled_at = '))
                ->then(Sql::value($now))
                ->then(Sql::raw(', finished_at = '))
                ->then(Sql::value($now))
                ->then(Sql::raw(' WHERE '))
                ->then(Sql::compare('id', Comparison::EQ, $batchId)),
        );
    }

    // Delete the batch that has the given ID.
    public async function delete(string $batchId): Awaitable<void> {
        await $this->deleteWhere(
            vec[Sql::compare('id', Comparison::EQ, $batchId)],
        );
    }

    // Prune all of the entries older than the given date.
    public function prune(\DateTimeInterface $before): Awaitable<int> {
        return $this->deleteWhere(vec[
            Sql::compare('finished_at', Comparison::NE, null),
            Sql::compare(
                'finished_at',
                Comparison::LT,
                (int)$before->getTimestamp(),
            ),
        ]);
    }

    // Prune all of the unfinished entries older than the given date.
    public function pruneUnfinished(
        \DateTimeInterface $before,
    ): Awaitable<int> {
        return $this->deleteWhere(vec[
            Sql::compare('finished_at', Comparison::EQ, null),
            Sql::compare(
                'created_at',
                Comparison::LT,
                (int)$before->getTimestamp(),
            ),
        ]);
    }

    // Prune all of the cancelled entries older than the given date.
    public function pruneCancelled(\DateTimeInterface $before): Awaitable<int> {
        return $this->deleteWhere(vec[
            Sql::compare('cancelled_at', Comparison::NE, null),
            Sql::compare(
                'created_at',
                Comparison::LT,
                (int)$before->getTimestamp(),
            ),
        ]);
    }

    // Execute the given callback within a storage specific transaction.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function transaction<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        return $this->connection->transaction(
            async (\Hacklar\Transaction $_tx) ==> await $callback(),
        );
    }

    /**
     * Rollback the last database transaction for the connection. Hack
     * transactions roll back when their callback throws, so there is no
     * open transaction to roll back here.
     */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function rollBack(): Awaitable<void> {}

    // Serialize the given value.
    protected function serialize(dict<string, mixed> $value): string {
        return \Hacklar\QueuedCommand::encodeJson($value);
    }

    // Unserialize the given value.
    protected function unserialize(string $serialized): dict<string, mixed> {
        try {
            return \Hacklar\QueuedCommand::stringKeyed(
                \Hacklar\QueuedCommand::decodeJson($serialized),
            );
        } catch (\Throwable $_) {
            return dict[];
        }
    }

    // Convert the given raw batch to a Batch object.
    protected function toBatch(\HackCompat\RawRow $batch): Batch {
        return $this->factory->make(
            $this,
            (string)\Hacklar\Value::scalar($batch['id'] ?? null),
            (string)\Hacklar\Value::scalar($batch['name'] ?? null),
            \Hacklar\Value::integer($batch['total_jobs'] ?? 0),
            \Hacklar\Value::integer($batch['pending_jobs'] ?? 0),
            \Hacklar\Value::integer($batch['failed_jobs'] ?? 0),
            self::jobIds($batch['failed_job_ids'] ?? null),
            $this->unserialize(
                (string)\Hacklar\Value::scalar($batch['options'] ?? ''),
            ),
            (new \DateTimeImmutable())->setTimestamp(
                \Hacklar\Value::integer($batch['created_at'] ?? 0),
            ),
            self::date($batch['cancelled_at'] ?? null),
            self::date($batch['finished_at'] ?? null),
        );
    }

    // Get the underlying database connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnection(): Connection {
        return $this->connection;
    }

    // Set the underlying database connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setConnection(Connection $connection): void {
        $this->connection = $connection;
    }

    private async function deleteWhere(vec<Sql> $where): Awaitable<int> {
        return (
            await $this->connection->execute(
                Sql::raw('DELETE FROM ')->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE '))
                    ->then(Sql::allOf($where)),
            )
        )['affected'];
    }

    private static function jobIds(mixed $encoded): vec<string> {
        if (!($encoded is string)) return vec[];
        try {
            $ids = \Hacklar\QueuedCommand::decodeJson($encoded);
        } catch (\Throwable $_) {
            return vec[];
        }
        if (!($ids is Traversable<_>)) return vec[];
        $result = vec[];
        foreach ($ids as $id)
            if ($id is arraykey) $result[] = (string)$id;
        return $result;
    }

    private static function date(mixed $timestamp): ?\DateTimeImmutable {
        if ($timestamp is null) return null;
        return (new \DateTimeImmutable())
            ->setTimestamp(\Hacklar\Value::integer($timestamp));
    }
}

// The new counts an atomic batch update writes.
type BatchCounts = shape(
    'pending_jobs' => int,
    'failed_jobs' => int,
    'failed_job_ids' => vec<string>,
);
