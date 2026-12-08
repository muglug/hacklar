namespace Illuminate\Database;

type QueryLogEntry = shape(
    'query' => string,
    'bindings' => vec<\HackCompat\Scalar>,
    'time' => float,
);
type RawQueryLogEntry = shape('raw_query' => string, 'time' => float);
type TransactionDurationHandler = (function(Connection, bool, float): void);
// The events a connection dispatches, as Laravel's connection fires them
// on the application dispatcher.
case type ConnectionDispatchedEvent = Events\QueryExecuted
    | Events\StatementPrepared
    | Events\ConnectionEvent;

final class Connection
    implements \Hacklar\SavepointExecutor, \Hacklar\TransactionAwareExecutor {
    use \Illuminate\Support\InteractsWithTime;
    private \Hacklar\SerialQueue $queue;
    private ?Awaitable<void> $closing = null;
    private bool $broken = false;
    private bool $loggingQueries = false;
    private vec<QueryLogEntry> $queryLog = vec[];
    private vec<(function(QueryLogEntry): void)> $listeners = vec[];
    private vec<(function(\Hacklar\Sql, Connection): void)> $beforeExecuting =
        vec[];
    private ?vec<QueryLogEntry> $pretended = null;
    private float $totalQueryDuration = 0.0;
    private vec<(num, TransactionDurationHandler)>
        $transactionDurationHandlers = vec[];
    private bool $recordsModified = false;
    private vec<shape(
        'threshold' => float,
        'handler' => (function(Connection, QueryLogEntry): void),
        'fired' => bool,
    )> $durationHandlers = vec[];
    private ?\Illuminate\Events\Dispatcher<ConnectionDispatchedEvent> $events =
        null;
    // Laravel reads the name from the connection's configuration; a
    // connection here is built from a driver, so the name defaults to the
    // driver's and DatabaseManager::add() sets the registered name.
    public function __construct(
        private \Hacklar\Driver $driver,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        private ?string $name = null,
    ) {
        $this->queue = new \Hacklar\SerialQueue();
    }

    public function getName(): string {
        return $this->name ?? $this->getDriverName();
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setName(string $name): this {
        $this->name = $name;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getEventDispatcher(
    ): ?\Illuminate\Events\Dispatcher<ConnectionDispatchedEvent> {
        return $this->events;
    }

    public function setEventDispatcher(
        \Illuminate\Events\Dispatcher<ConnectionDispatchedEvent> $events,
    ): void {
        $this->events = $events;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function unsetEventDispatcher(): void {
        $this->events = null;
    }

    // Dispatches $event when the connection has a dispatcher.
    protected async function event(
        ConnectionDispatchedEvent $event,
    ): Awaitable<void> {
        $events = $this->events;
        if ($events is nonnull) await $events->dispatch($event);
    }

    // Laravel's fireConnectionEvent() takes the event's name; the typed
    // event is passed here instead.
    protected function fireConnectionEvent(
        Events\ConnectionEvent $event,
    ): Awaitable<void> {
        return $this->event($event);
    }
    public function dialect(): \Hacklar\Dialect {
        return $this->driver->dialect();
    }

    public function owns(\Hacklar\Transaction $tx): bool {
        return $tx->usesDriver($this->driver);
    }

    public function currentTransaction(): ?\Hacklar\Transaction {
        $scope = \Hacklar\ConnectionContext::current($this->driver);
        return $scope is \Hacklar\Transaction ? $scope : null;
    }

    private function schedule<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        invariant($this->closing is null, 'Database is closing');
        return $this->queue->run(async () ==> {
            invariant(
                !$this->broken,
                'Connection is unusable after failed rollback',
            );
            return await $work();
        });
    }

    // Runs a statement on the connection, or in the transaction or scope
    // the current async context holds. While pretending, nothing runs.
    public async function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $pretended = $this->pretended;
        if ($pretended is nonnull) {
            $pretended[] = self::entry($sql, 0.0);
            $this->pretended = $pretended;
            return shape('rows' => vec[], 'affected' => 0);
        }
        foreach ($this->beforeExecuting as $callback)
            $callback($sql, $this);
        if ($this->events is nonnull)
            await $this->event(new Events\StatementPrepared($this, $sql));
        $started = (float)\microtime(true);
        $scope = \Hacklar\ConnectionContext::current($this->driver);
        if ($scope is nonnull) {
            $result = await $scope->execute($sql);
        } else {
            $result =
                await $this->schedule(() ==> $this->driver->execute($sql));
        }
        $elapsed = $this->getElapsedTime($started);
        $this->logQuery($sql, $elapsed);
        if ($this->events is nonnull)
            await $this->event(new Events\QueryExecuted(
                $sql->text(),
                $sql->bindings(),
                $elapsed,
                $this,
            ));
        return $result;
    }

    // Milliseconds since a microtime(true) start, to two places.
    protected function getElapsedTime(float $start): float {
        return
            \HH\Lib\Math\round(((float)\microtime(true) - $start) * 1000.0, 2);
    }

    // Runs before each statement that is actually executed.
    public function beforeExecuting(
        (function(\Hacklar\Sql, Connection): void) $callback,
    ): this {
        $this->beforeExecuting[] = $callback;
        return $this;
    }

    public function isUniqueConstraintError(\Throwable $exception): bool {
        return \Hacklar\SoftDeleteCreation::isDuplicateKey($exception);
    }

    public function getDriverTitle(): string {
        return
            $this->dialect() === \Hacklar\Dialect::MYSQL ? 'MySQL' : 'SQLite';
    }

    private static function entry(
        \Hacklar\Sql $sql,
        float $time,
    ): QueryLogEntry {
        return shape(
            'query' => $sql->text(),
            'bindings' => $sql->bindings(),
            'time' => $time,
        );
    }

    // Records a query that ran for $time milliseconds.
    public function logQuery(\Hacklar\Sql $sql, float $time): void {
        $entry = self::entry($sql, $time);
        $this->totalQueryDuration += $time;
        if ($this->loggingQueries) $this->queryLog[] = $entry;
        foreach ($this->listeners as $listener)
            $listener($entry);
        foreach ($this->durationHandlers as $index => $handler) {
            if (
                $handler['fired'] ||
                $this->totalQueryDuration <= $handler['threshold']
            ) continue;
            $this->durationHandlers[$index]['fired'] = true;
            $handler['handler']($this, $entry);
        }
    }

    public function listen((function(QueryLogEntry): void) $callback): void {
        $this->listeners[] = $callback;
    }

    public function enableQueryLog(): void {
        $this->loggingQueries = true;
    }

    public function disableQueryLog(): void {
        $this->loggingQueries = false;
    }

    public function logging(): bool {
        return $this->loggingQueries;
    }

    public function getQueryLog(): vec<QueryLogEntry> {
        return $this->queryLog;
    }

    public function flushQueryLog(): void {
        $this->queryLog = vec[];
    }

    // The query log with each statement's bindings written into its SQL.
    public function getRawQueryLog(): vec<RawQueryLogEntry> {
        return \HH\Lib\Vec\map(
            $this->queryLog,
            $entry ==> shape(
                'raw_query' => $this->substituteBindingsIntoRawSql(
                    $entry['query'],
                    $entry['bindings'],
                ),
                'time' => $entry['time'],
            ),
        );
    }

    // Runs $callback with an empty, enabled query log and returns the
    // queries it ran; the previous log and logging state are restored.
    public async function withFreshQueryLog(
        (function(): Awaitable<void>) $callback,
    ): Awaitable<vec<QueryLogEntry>> {
        $logging = $this->loggingQueries;
        $log = $this->queryLog;
        $this->loggingQueries = true;
        $this->queryLog = vec[];
        try {
            await $callback();
            return $this->queryLog;
        } finally {
            $this->loggingQueries = $logging;
            $this->queryLog = $log;
        }
    }

    // The SQL with each ? placeholder outside quotes replaced by its
    // binding as a literal.
    public function substituteBindingsIntoRawSql(
        string $text,
        vec<\HackCompat\Scalar> $bindings,
    ): string {
        $out = '';
        $next = 0;
        $quote = null;
        $length = \HH\Lib\Str\length($text);
        for ($i = 0; $i < $length; $i++) {
            $char = $text[$i];
            if ($quote is nonnull) {
                if ($char === $quote) $quote = null;
                $out .= $char;
            } else if ($char === "'" || $char === '`' || $char === '"') {
                $quote = $char;
                $out .= $char;
            } else if ($char === '?' && $next < \HH\Lib\C\count($bindings)) {
                $out .= $this->escape($bindings[$next]);
                $next++;
            } else {
                $out .= $char;
            }
        }
        return $out;
    }

    // A SQL literal for $value, for logging and raw SQL output.
    public function escape(mixed $value, bool $binary = false): string {
        if ($value is null) return 'null';
        if ($binary) {
            invariant(
                $value is string,
                'Only strings can be escaped as binary',
            );
            return $this->escapeBinary($value);
        }
        if ($value is int || $value is float) return (string)$value;
        if ($value is bool) return $this->escapeBool($value);
        if (!($value is string))
            throw new \RuntimeException(
                'The database connection does not support escaping this value.',
            );
        if (\HH\Lib\Str\contains($value, "\0"))
            throw new \RuntimeException(
                'Strings with null bytes cannot be escaped. Use the binary escape option.',
            );
        return $this->escapeString($value);
    }

    protected function escapeString(string $value): string {
        $escaped = \HH\Lib\Str\replace($value, "'", "''");
        if ($this->dialect() === \Hacklar\Dialect::MYSQL)
            $escaped = \HH\Lib\Str\replace($escaped, '\\', '\\\\');
        return "'".$escaped."'";
    }

    protected function escapeBool(bool $value): string {
        return $value ? '1' : '0';
    }

    protected function escapeBinary(string $value): string {
        return "x'".\bin2hex($value)."'";
    }

    // Laravel's write-connection stickiness: whether this connection has
    // changed rows since the state was last reset.
    public function recordsHaveBeenModified(bool $value = true): void {
        if (!$this->recordsModified) $this->recordsModified = $value;
    }

    public function setRecordModificationState(bool $value): this {
        $this->recordsModified = $value;
        return $this;
    }

    public function forgetRecordModificationState(): void {
        $this->recordsModified = false;
    }

    public function hasModifiedRecords(): bool {
        return $this->recordsModified;
    }

    // Milliseconds spent in queries since the last reset.
    public function totalQueryDuration(): float {
        return $this->totalQueryDuration;
    }

    public function resetTotalQueryDuration(): void {
        $this->totalQueryDuration = 0.0;
    }

    public function allowQueryDurationHandlersToRunAgain(): void {
        $this->durationHandlers = \HH\Lib\Vec\map(
            $this->durationHandlers,
            $handler ==> {
                $handler['fired'] = false;
                return $handler;
            },
        );
    }

    // Calls $handler once total query time passes $threshold milliseconds.
    public function whenQueryingForLongerThan(
        float $threshold,
        (function(Connection, QueryLogEntry): void) $handler,
    ): void {
        $this->durationHandlers[] = shape(
            'threshold' => $threshold,
            'handler' => $handler,
            'fired' => false,
        );
    }

    // The statements $callback would run, without running them.
    public async function pretend(
        (function(Connection): Awaitable<void>) $callback,
    ): Awaitable<vec<QueryLogEntry>> {
        $previous = $this->pretended;
        $this->pretended = vec[];
        try {
            await $callback($this);
            return $this->pretendedQueries();
        } finally {
            $this->pretended = $previous;
        }
    }

    private function pretendedQueries(): vec<QueryLogEntry> {
        return $this->pretended ?? vec[];
    }

    public function pretending(): bool {
        return $this->pretended is nonnull;
    }

    // Runs $callback for real while the connection is pretending.
    public async function withoutPretending<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $pretended = $this->pretended;
        $this->pretended = null;
        try {
            return await $callback();
        } finally {
            $this->pretended = $pretended;
        }
    }

    public async function select(
        \Hacklar\Sql $query,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        $result = await $this->execute($query);
        return $result['rows'];
    }

    public function selectFromWriteConnection(
        \Hacklar\Sql $query,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        return $this->select($query);
    }

    public async function selectOne(
        \Hacklar\Sql $query,
    ): Awaitable<?\HackCompat\RawRow> {
        $rows = await $this->select($query);
        return $rows[0] ?? null;
    }

    // The first column of the first row.
    public async function scalar(\Hacklar\Sql $query): Awaitable<mixed> {
        $row = await $this->selectOne($query);
        if ($row is null) return null;
        if (\HH\Lib\C\count($row) > 1)
            throw new MultipleColumnsSelectedException();
        return \HH\Lib\C\first($row);
    }

    public async function statement(\Hacklar\Sql $query): Awaitable<bool> {
        $pretending = $this->pretending();
        await $this->execute($query);
        if (!$pretending) $this->recordsHaveBeenModified();
        return true;
    }

    public async function affectingStatement(
        \Hacklar\Sql $query,
    ): Awaitable<int> {
        $pretending = $this->pretending();
        $result = await $this->execute($query);
        if (!$pretending)
            $this->recordsHaveBeenModified($result['affected'] > 0);
        return $result['affected'];
    }

    public function insert(\Hacklar\Sql $query): Awaitable<bool> {
        return $this->statement($query);
    }

    public function update(\Hacklar\Sql $query): Awaitable<int> {
        return $this->affectingStatement($query);
    }

    public function delete(\Hacklar\Sql $query): Awaitable<int> {
        return $this->affectingStatement($query);
    }

    public function unprepared(\Hacklar\Sql $query): Awaitable<bool> {
        return $this->statement($query);
    }

    public function getDriverName(): string {
        return
            $this->dialect() === \Hacklar\Dialect::MYSQL ? 'mysql' : 'sqlite';
    }

    public function transactionLevel(): int {
        return $this->currentTransaction()?->level() ?? 0;
    }

    // Runs $callback after the current transaction commits, or now.
    public async function afterCommit(
        (function(): Awaitable<void>) $callback,
    ): Awaitable<void> {
        $current = $this->currentTransaction();
        if ($current is nonnull && !$current->isTestBaseline()) {
            $current->afterCommit($callback);
            return;
        }
        await $callback();
    }

    private static async function scoped<TScope as \Hacklar\ConnectionScope, T>(
        TScope $scope,
        (function(TScope): Awaitable<T>) $callback,
    ): Awaitable<T> {
        try {
            $value = await $callback($scope);
        } finally {
            $failure = await $scope->finish();
        }
        if ($failure is nonnull) throw $failure;
        return $value;
    }

    public function withConnection<T>(
        (function(\Hacklar\ConnectionScope): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $current = \Hacklar\ConnectionContext::current($this->driver);
        if ($current is nonnull) return $callback($current);
        return $this->schedule(() ==> {
            $scope = new \Hacklar\ConnectionScope($this->driver);
            return \Hacklar\ConnectionContext::using(
                $this->driver,
                $scope,
                () ==> self::scoped($scope, $callback),
            );
        });
    }

    public function withSavepointIfNeeded<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $current = $this->currentTransaction();
        return $current is nonnull
            ? $current->withSavepointIfNeeded($work)
            : $work();
    }

    public async function transaction<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $callback,
        int $attempts = 1,
        bool $immediate = false,
    ): Awaitable<T> {
        invariant($attempts > 0, 'Transaction attempts must be positive');
        invariant(
            !$immediate || $this->dialect() === \Hacklar\Dialect::SQLITE,
            'BEGIN IMMEDIATE needs SQLite',
        );
        $current = $this->currentTransaction();
        if ($current is nonnull) {
            await $this->fireConnectionEvent(
                new Events\TransactionBeginning($this),
            );
            try {
                $nested = await $current->savepoint($callback);
            } catch (\Throwable $error) {
                await $this->fireConnectionEvent(
                    new Events\TransactionRolledBack($this),
                );
                throw $error;
            }
            await $this->fireConnectionEvent(
                new Events\TransactionCommitted($this),
            );
            return $nested;
        }
        // Rollback events wait until the connection is released, so their
        // listeners may query it.
        $rollbacks = new \HH\Lib\Ref(0);
        try {
            $result = await $this->runTransaction(
                $callback,
                $attempts,
                $immediate,
                $rollbacks,
            );
        } finally {
            for ($i = 0; $i < $rollbacks->value; $i++)
                await $this->fireConnectionEvent(
                    new Events\TransactionRolledBack($this),
                );
        }
        // Release the connection before callbacks run, so a handler may start a
        // transaction of its own. A callback failure cannot roll back a commit.
        list($value, $committed) = $result;
        foreach ($committed->committedActions() as $action)
            await $action();
        await $this->fireConnectionEvent(
            new Events\TransactionCommitted($this),
        );
        return $value;
    }

    private function runTransaction<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $callback,
        int $attempts,
        bool $immediate,
        \HH\Lib\Ref<int> $rollbacks,
    ): Awaitable<(T, \Hacklar\Transaction)> {
        return $this->schedule(async () ==> {
            for ($attempt = 1; ; $attempt++) {
                $tx = new \Hacklar\Transaction($this->driver);
                $startedAt = (float)\microtime(true);
                await $this->driver->execute(
                    $immediate
                        ? \Hacklar\Sql::raw('BEGIN IMMEDIATE')
                        : \Hacklar\Sql::raw('BEGIN'),
                );
                try {
                    // Listeners on the connection's own transaction events
                    // run inside the transaction, so their queries join it.
                    $value = await \Hacklar\ConnectionContext::using(
                        $this->driver,
                        $tx,
                        () ==> self::scoped($tx, async $scope ==> {
                            await $this->fireConnectionEvent(
                                new Events\TransactionBeginning($this),
                            );
                            $inner = await $callback($scope);
                            await $this->fireConnectionEvent(
                                new Events\TransactionCommitting($this),
                            );
                            return $inner;
                        }),
                    );
                    await $this->driver->execute(\Hacklar\Sql::raw('COMMIT'));
                    $this->transactionFinished($startedAt, true);
                    return tuple($value, $tx);
                } catch (\Throwable $error) {
                    try {
                        await $this->driver
                            ->execute(\Hacklar\Sql::raw('ROLLBACK'));
                    } catch (\Throwable $rollback) {
                        $this->broken = true;
                        throw $rollback;
                    }
                    $rollbacks->value++;
                    $this->transactionFinished($startedAt, false);
                    if (
                        $attempt >= $attempts ||
                        !$this->causedByConcurrencyError($error)
                    )
                        throw $error;
                }
            }
        });
    }

    // Calls $handler when a top-level transaction attempt commits or rolls
    // back after more than $threshold milliseconds, with the connection,
    // whether it committed, and its duration in milliseconds.
    public function whenTransactionRunsLongerThan(
        num $threshold,
        TransactionDurationHandler $handler,
    ): void {
        $this->transactionDurationHandlers[] = tuple($threshold, $handler);
    }

    private function transactionFinished(
        float $startedAt,
        bool $committed,
    ): void {
        if (\HH\Lib\C\is_empty($this->transactionDurationHandlers)) return;
        $duration = $this->getElapsedTime($startedAt);
        foreach (
            $this->transactionDurationHandlers as list($threshold, $handler)
        )
            if ($duration > $threshold) $handler($this, $committed, $duration);
    }

    protected function causedByConcurrencyError(\Throwable $e): bool {
        if ((new ConcurrencyErrorDetector())->causedByConcurrencyError($e))
            return true;
        $message = \HH\Lib\Str\lowercase($e->getMessage());
        return \HH\Lib\C\any(
            vec[
                'deadlock',
                'database is locked',
                'database table is locked',
                'lock wait timeout exceeded',
            ],
            $text ==> \HH\Lib\Str\contains($message, $text),
        );
    }

    public function disconnect(): Awaitable<void> {
        return $this->close();
    }

    // The number of open connections to the server; SQLite has none.
    public async function threadCount(): Awaitable<?int> {
        if ($this->dialect() !== \Hacklar\Dialect::MYSQL) return null;
        $row = await $this->selectOne(
            \Hacklar\Sql::raw(
                'SELECT variable_value AS value FROM performance_schema.session_status WHERE variable_name = ',
            )->then(\Hacklar\Sql::value('threads_connected')),
        );
        $value = $row['value'] ?? null;
        return $value is null ? null : \Hacklar\Value::integer($value);
    }

    // The database server's version.
    public async function getServerVersion(): Awaitable<string> {
        $version = await $this->scalar(
            $this->dialect() === \Hacklar\Dialect::MYSQL
                ? \Hacklar\Sql::raw('SELECT VERSION()')
                : \Hacklar\Sql::raw('SELECT sqlite_version()'),
        );
        return $version is string ? $version : '';
    }

    // Laravel's schema builder for this connection's driver.
    public function getSchemaBuilder(): Schema\Builder {
        return $this->dialect() === \Hacklar\Dialect::MYSQL
            ? new Schema\MySqlBuilder($this)
            : new Schema\SQLiteBuilder($this);
    }

    public function getSchemaGrammar(): Schema\Grammars\Grammar {
        return Schema\Grammars\Grammar::for($this->dialect());
    }

    public function getPostProcessor(): Query\Processors\Processor {
        return $this->dialect() === \Hacklar\Dialect::MYSQL
            ? new Query\Processors\MySqlProcessor()
            : new Query\Processors\SQLiteProcessor();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getSchemaState(): Schema\SchemaState {
        return $this->dialect() === \Hacklar\Dialect::MYSQL
            ? new Schema\MySqlSchemaState($this)
            : new Schema\SqliteSchemaState($this);
    }

    public function close(): Awaitable<void> {
        $this->closing ??= $this->queue->run(() ==> $this->driver->close());
        return $this->closing;
    }
}
