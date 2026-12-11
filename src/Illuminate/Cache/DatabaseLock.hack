namespace Illuminate\Cache;

use type Hacklar\{Dialect, Executor, Sql};

/**
 * Laravel's database lock, in a table with Laravel's `key`, `owner` and
 * `expiration` columns. On MySQL an UPDATE that matched
 * the row without changing it counts as claimed, which Laravel's
 * changed-rows check misses. The connection may be a transaction, which
 * counts as transaction level 1 for the concurrency-error rules.
 */
final class DatabaseLock extends Lock {
    use \Illuminate\Database\DetectsConcurrencyErrors;

    public function __construct(
        protected Executor $connection,
        protected string $table,
        string $name,
        int $seconds,
        ?string $owner = null,
        protected ?(int, int) $lottery = tuple(2, 100),
        protected int $defaultTimeoutInSeconds = 86400,
        ?\Hacklar\Clock $clock = null,
    ) {
        parent::__construct($name, $seconds, $owner);
        $this->clock = $clock;
    }

    public async function acquire(): Awaitable<bool> {
        $values = Sql::join(
            vec[
                Sql::value($this->name),
                Sql::value($this->owner),
                Sql::value($this->expiresAt()),
            ],
            Sql::raw(', '),
        )->parens();
        $mysql = $this->connection->dialect() === Dialect::MYSQL;
        try {
            $inserted = await $this->connection->execute(
                (
                    $mysql
                        ? Sql::raw('INSERT IGNORE INTO ')
                        : Sql::raw('INSERT INTO ')
                )
                    ->then(Sql::identifier($this->table))
                    ->then(
                        Sql::raw(' (')->then(Sql::identifier('key'))
                            ->then(Sql::raw(', owner, expiration) VALUES ')),
                    )
                    ->then($values)
                    ->then(
                        $mysql
                            ? Sql::raw('')
                            : Sql::raw(' ON CONFLICT(')
                                ->then(Sql::identifier('key'))
                                ->then(Sql::raw(') DO NOTHING')),
                    ),
            );
            $acquired = $inserted['affected'] > 0;
        } catch (\Illuminate\Database\QueryException $e) {
            if (
                $this->transactionLevel() > 0 &&
                $this->causedByConcurrencyError($e)
            )
                throw $e;
            $acquired = false;
        }
        if (!$acquired) {
            $updated = await $this->connection->execute(
                Sql::raw('UPDATE ')
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' SET owner = '))
                    ->then(Sql::value($this->owner))
                    ->then(Sql::raw(', expiration = '))
                    ->then(Sql::value($this->expiresAt()))
                    ->then(
                        Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                            ->then(Sql::raw(' = ')),
                    )
                    ->then(Sql::value($this->name))
                    ->then(Sql::raw(' AND (owner = '))
                    ->then(Sql::value($this->owner))
                    ->then(Sql::raw(' OR expiration <= '))
                    ->then(Sql::value($this->currentTime()))
                    ->then(Sql::raw(')')),
            );
            $acquired = await $this->matched($updated['affected']);
        }
        $lottery = $this->lottery;
        if ($lottery is nonnull && \random_int(1, $lottery[1]) <= $lottery[0])
            await $this->pruneExpiredLocks();
        return $acquired;
    }

    <<__Override>>
    public async function refresh(?int $seconds = null): Awaitable<bool> {
        $seconds ??= $this->seconds;
        $updated = await $this->connection->execute(
            Sql::raw('UPDATE ')
                ->then(Sql::identifier($this->table))
                ->then(Sql::raw(' SET expiration = '))
                ->then(Sql::value($this->expiresAt($seconds)))
                ->then(
                    Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                        ->then(Sql::raw(' = ')),
                )
                ->then(Sql::value($this->name))
                ->then(Sql::raw(' AND owner = '))
                ->then(Sql::value($this->owner))
                ->then(Sql::raw(' AND expiration > '))
                ->then(Sql::value($this->currentTime())),
        );
        return await $this->matched($updated['affected']);
    }

    // Whether an UPDATE claimed the lock row. MySQL counts changed rows
    // rather than matched ones, so a match that left the row as it was
    // (the same owner and expiry within one second) is confirmed by
    // reading the owner back.
    private async function matched(int $affected): Awaitable<bool> {
        if ($affected >= 1) return true;
        if ($this->connection->dialect() !== Dialect::MYSQL) return false;
        return (await $this->getCurrentOwner()) === $this->owner;
    }

    protected function expiresAt(?int $seconds = null): int {
        $seconds ??= $this->seconds;
        $lockTimeout = $seconds > 0 ? $seconds : $this->defaultTimeoutInSeconds;
        return $this->currentTime() + $lockTimeout;
    }

    public async function release(): Awaitable<bool> {
        try {
            return await $this->deleteOwned();
        } catch (\Throwable $e) {
            if (
                $this->causedByConcurrencyError($e) &&
                $this->transactionLevel() === 0
            )
                return true;
            throw $e;
        }
    }

    private async function deleteOwned(): Awaitable<bool> {
        $result = await $this->connection->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->table))
                ->then(
                    Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                        ->then(Sql::raw(' = ')),
                )
                ->then(Sql::value($this->name))
                ->then(Sql::raw(' AND owner = '))
                ->then(Sql::value($this->owner)),
        );
        return $result['affected'] > 0;
    }

    public async function forceRelease(): Awaitable<void> {
        await $this->connection->execute(
            Sql::raw('DELETE FROM ')
                ->then(Sql::identifier($this->table))
                ->then(
                    Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                        ->then(Sql::raw(' = ')),
                )
                ->then(Sql::value($this->name)),
        );
    }

    // Deletes every expired lock.
    public async function pruneExpiredLocks(): Awaitable<void> {
        try {
            await $this->connection->execute(
                Sql::raw('DELETE FROM ')
                    ->then(Sql::identifier($this->table))
                    ->then(Sql::raw(' WHERE expiration <= '))
                    ->then(Sql::value($this->currentTime())),
            );
        } catch (\Throwable $e) {
            if (
                !$this->causedByConcurrencyError($e) ||
                $this->transactionLevel() > 0
            )
                throw $e;
        }
    }

    // The connection's transaction level; a transaction scope is level 1.
    private function transactionLevel(): int {
        $connection = $this->connection;
        if ($connection is \Illuminate\Database\Connection)
            return $connection->transactionLevel();
        return $connection is \Hacklar\Transaction ? 1 : 0;
    }

    // The name of the lock's connection; null when it is not a named
    // connection (a transaction scope or another executor).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnectionName(): ?string {
        $connection = $this->connection;
        return $connection is \Illuminate\Database\Connection
            ? $connection->getName()
            : null;
    }

    protected async function getCurrentOwner(): Awaitable<?string> {
        $row = (
            await $this->connection->execute(
                Sql::raw('SELECT owner FROM ')
                    ->then(Sql::identifier($this->table))
                    ->then(
                        Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                            ->then(Sql::raw(' = ')),
                    )
                    ->then(Sql::value($this->name))
                    ->then(Sql::raw(' AND expiration > '))
                    ->then(Sql::value($this->currentTime())),
            )
        )['rows'][0] ??
            null;
        $owner = $row['owner'] ?? null;
        return $owner is string ? $owner : null;
    }

    /**
     * Whether this owner still holds the lock, read through $db so a
     * workflow can check its lease inside its own transaction (locking the
     * row on MySQL). Not in Laravel.
     */
    public async function ownsSql(Executor $db): Awaitable<bool> {
        $query = Sql::raw('SELECT owner, expiration FROM ')
            ->then(Sql::identifier($this->table))
            ->then(
                Sql::raw(' WHERE ')->then(Sql::identifier('key'))
                    ->then(Sql::raw(' = ')),
            )
            ->then(Sql::value($this->name));
        if ($db is \Hacklar\Transaction && $db->dialect() === Dialect::MYSQL)
            $query = $query->then(Sql::raw(' FOR UPDATE'));
        $row = (await $db->execute($query))['rows'][0] ?? null;
        return ($row['owner'] ?? null) === $this->owner &&
            \Hacklar\Value::integer($row['expiration'] ?? 0) >
                $this->currentTime();
    }
}
