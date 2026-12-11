namespace Illuminate\Database;

use namespace HH\Lib\{C, Str, Vec};

type QueryLogEntry = shape(
    'query' => string,
    'bindings' => vec<\HackCompat\Scalar>,
    'time' => float,
    'readWriteType' => ?string,
);
type RawQueryLogEntry = shape('raw_query' => string, 'time' => float);
type TransactionDurationHandler = (function(Connection, bool, float): void);
// Laravel's connection configuration array, as config/database.php and
// ConfigurationUrlParser give it.
type ConnectionConfig = dict<string, mixed>;
// Builds the connection for a driver, as Connection::resolverFor() takes.
type ConnectionResolverCallback = (function(
    \Hacklar\Driver,
    string,
    string,
    ConnectionConfig,
): Connection);
// Re-opens a connection whose link was lost, as setReconnector() takes.
type Reconnector = (function(Connection): Awaitable<void>);
// The events a connection dispatches, as Laravel's connection fires them
// on the application dispatcher.
case type ConnectionDispatchedEvent = Events\QueryExecuted
    | Events\StatementPrepared
    | Events\ConnectionEvent;

/**
 * Laravel's Connection, over a \Hacklar\Driver (the async MySQL client or
 * PDO SQLite) in place of a PDO. Statements are checked \Hacklar\Sql
 * values that carry their bindings, so the methods take one argument
 * where Laravel's take a query string and bindings, and they are async.
 * MySqlConnection, MariaDbConnection and SQLiteConnection supply the
 * driver-specific parts.
 *
 * Driver errors are thrown as QueryException, or
 * UniqueConstraintViolationException for a unique key, with the driver's
 * exception as the previous one. Read and write handles are separate
 * connections, since each driver needs its own serial queue: setReadPdo()
 * takes the read Connection (DatabaseManager pairs them, and wraps both in
 * a \Hacklar\ReadWriteConnection), getReadPdo() returns the driver reads
 * use, and select() runs on the read connection unless reads are pinned to
 * this one (useWriteConnectionWhenReading(), usingWritePdo(), an open
 * transaction, or modified records on a sticky connection). The stickiness
 * switches are connection-wide state, as in Laravel, so concurrent async
 * callers on one connection share them.
 *
 * table() and query() take the model class, whose generated builder is the
 * typed query builder for its table. A lost link (a lost connection during
 * commit or rollback, or disconnect()) marks the connection missing, and
 * reconnectIfMissingConnection() reopens it through the reconnector before
 * the next statement or transaction, as Laravel does when its PDO is null.
 *
 * Left out: macros, which need __call; the PostgreSQL direct (pooled)
 * connection, so hasDirectConnection() is always false; cursor fetch
 * modes and bindValues(), as bindings travel inside each \Hacklar\Sql.
 * selectResultSets() returns the driver's single result set.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's base connection, used directly and by the driver connections. */
class Connection
    implements
        ConnectionInterface,
        \Hacklar\SavepointExecutor,
        \Hacklar\TransactionAwareExecutor {
    use \Illuminate\Support\InteractsWithTime;
    use DetectsConcurrencyErrors;
    use DetectsLostConnections;
    use Concerns\ManagesTransactions;

    private \Hacklar\SerialQueue $queue;
    private ?Awaitable<void> $closing = null;
    private bool $broken = false;
    private bool $loggingQueries = false;
    private vec<QueryLogEntry> $queryLog = vec[];
    private vec<(function(Events\QueryExecuted): void)> $listeners = vec[];
    // Laravel's listen() registers on the event dispatcher, so unsetting
    // the dispatcher silences the listeners until one is set again.
    private bool $listenersPaused = false;
    private vec<(function(\Hacklar\Sql, Connection): void)> $beforeExecuting =
        vec[];
    private ?vec<QueryLogEntry> $pretended = null;
    private float $totalQueryDuration = 0.0;
    private bool $recordsModified = false;
    private vec<shape(
        'threshold' => float,
        'handler' => (function(Connection, Events\QueryExecuted): void),
        'fired' => bool,
    )> $durationHandlers = vec[];
    private ?\Illuminate\Events\Dispatcher<ConnectionDispatchedEvent> $events =
        null;
    protected ?Query\Grammars\Grammar $queryGrammar = null;
    protected ?Schema\Grammars\Grammar $schemaGrammar = null;
    protected ?Query\Processors\Processor $postProcessor = null;
    protected ?Reconnector $reconnector = null;
    protected bool $reconnecting = false;
    protected ?string $readWriteType = null;
    protected ?string $latestReadWriteTypeUsed = null;
    // Whether reads use this (write) connection instead of the read one.
    protected bool $readOnWriteConnection = false;
    // The paired read connection, as Laravel's read PDO.
    protected ?Connection $readPdo = null;
    protected ConnectionConfig $readPdoConfig = dict[];
    // Set when the link was lost or dropped, as Laravel's null PDO.
    protected bool $missingConnection = false;
    protected static dict<string, ConnectionResolverCallback> $resolvers =
        dict[];

    // Laravel takes the PDO, database name, table prefix and configuration;
    // the name is the configuration's, as in Laravel, defaulting to the
    // driver's, and DatabaseManager::add() sets the registered name.
    public function __construct(
        private \Hacklar\Driver $driver,
        protected string $database = '',
        protected string $tablePrefix = '',
        protected ConnectionConfig $config = dict[],
    ) {
        $this->queue = new \Hacklar\SerialQueue();
    }

    public function getName(): string {
        $name = $this->config['name'] ?? null;
        return $name is string ? $name : $this->getDriverName();
    }

    // The name, with "::read" or "::write" when the type is set.
    public function getNameWithReadWriteType(): string {
        $type = $this->readWriteType;
        return $type is null ? $this->getName() : $this->getName().'::'.$type;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setName(string $name): this {
        $this->config['name'] = $name;
        return $this;
    }

    // One configuration option, or null.
    // One configuration option, or the whole configuration when null.
    public function getConfig(?string $option = null): mixed {
        if ($option is null) return $this->config;
        return $this->config[$option] ?? null;
    }

    protected function getConnectionDetails(): ConnectionDetails {
        $config = $this->latestReadWriteTypeUsed === 'read' &&
            !C\is_empty($this->readPdoConfig)
            ? $this->readPdoConfig
            : $this->config;
        $port = $config['port'] ?? null;
        $host = $config['host'] ?? null;
        $socket = $config['unix_socket'] ?? null;
        return shape(
            'driver' => $this->getDriverName(),
            'name' => $this->getNameWithReadWriteType(),
            'host' =>
                $host is string || $host is vec<_> ? self::hosts($host) : null,
            'port' => $port is arraykey ? $port : null,
            'database' => $this->getDatabaseName(),
            'unix_socket' => $socket is string ? $socket : null,
        );
    }

    private static function hosts(mixed $host): ConnectionHost {
        return $host is string
            ? $host
            : Vec\map($host as vec<_>, $item ==> (string)$item);
    }

    public function getDatabaseName(): string {
        return $this->database;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setDatabaseName(string $database): this {
        $this->database = $database;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getTablePrefix(): string {
        return $this->tablePrefix;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setTablePrefix(string $prefix): this {
        $this->tablePrefix = $prefix;
        // Laravel's grammars read the prefix from the connection.
        $this->queryGrammar?->setTablePrefix($prefix);
        $this->schemaGrammar?->setTablePrefix($prefix);
        return $this;
    }

    // Runs $callback with no table prefix, then restores it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function withoutTablePrefix<T>(
        (function(Connection): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $prefix = $this->tablePrefix;
        $this->setTablePrefix('');
        try {
            return await $callback($this);
        } finally {
            $this->setTablePrefix($prefix);
        }
    }

    // "read" or "write" for one side of a read/write pair.
    public function setReadWriteType(?string $readWriteType): this {
        $this->readWriteType = $readWriteType;
        return $this;
    }

    protected function latestReadWriteTypeUsed(): ?string {
        return $this->latestReadWriteTypeUsed;
    }

    // Laravel's PDO accessors return the driver handle here.
    public function getPdo(): \Hacklar\Driver {
        return $this->driver;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRawPdo(): \Hacklar\Driver {
        return $this->driver;
    }

    // The driver reads use: the read connection's, unless reads are pinned
    // to this connection.
    public function getReadPdo(): \Hacklar\Driver {
        return $this->readConnection()->getPdo();
    }

    // The paired read connection's driver, if one is set.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRawReadPdo(): ?\Hacklar\Driver {
        return $this->readPdo?->getRawPdo();
    }

    // The connection reads run on, as Laravel's getReadPdo() chooses: this
    // one inside a transaction, when reads are pinned to the write
    // connection, or when records were modified on a sticky connection.
    private function readConnection(): Connection {
        $reader = $this->readPdo;
        if (
            $reader is null ||
            $this->transactionLevel() > 0 ||
            $this->readOnWriteConnection ||
            ($this->recordsModified && $this->getConfig('sticky') === true)
        ) return $this;
        return $reader;
    }

    // Laravel's getPdoForSelect(): the read driver, or the write one.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getPdoForSelect(
        bool $useReadPdo = true,
    ): \Hacklar\Driver {
        return $useReadPdo ? $this->getReadPdo() : $this->getPdo();
    }

    // A new driver: the transaction levels of the old one are forgotten.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setPdo(\Hacklar\Driver $pdo): this {
        $this->driver = $pdo;
        $this->broken = false;
        $this->closing = null;
        $this->missingConnection = false;
        $this->manualTransaction = null;
        $this->manualSavepoints = vec[];
        return $this;
    }

    // Pairs the read connection; null makes reads use this connection.
    public function setReadPdo(?Connection $pdo): this {
        $this->readPdo = $pdo;
        return $this;
    }

    // The read side's configuration, for the connection details of reads.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setReadPdoConfig(ConnectionConfig $config): this {
        $this->readPdoConfig = $config;
        return $this;
    }

    // Pins reads to the write connection, or releases them.
    public function useWriteConnectionWhenReading(bool $value = true): this {
        $this->readOnWriteConnection = $value;
        return $this;
    }

    // Whether reads are pinned to the write connection, which
    // \Hacklar\ReadWriteConnection consults when it picks a side.
    public function readsFromWriteConnection(): bool {
        return $this->readOnWriteConnection;
    }

    // Runs $callback with reads pinned to the write connection.
    public async function usingWritePdo<T>(
        (function(Connection): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $readOnWriteConnection = $this->readOnWriteConnection;
        $this->useWriteConnectionWhenReading();
        try {
            return await $callback($this);
        } finally {
            $this->useWriteConnectionWhenReading($readOnWriteConnection);
        }
    }

    // Runs $callback with reads on the read connection even when sticky;
    // records it modifies still count afterwards.
    public async function usingReadPdo<T>(
        (function(Connection): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $readOnWriteConnection = $this->readOnWriteConnection;
        $recordsModified = $this->recordsModified;
        $this->readOnWriteConnection = false;
        $this->recordsModified = false;
        try {
            return await $callback($this);
        } finally {
            $this->readOnWriteConnection = $readOnWriteConnection;
            if ($recordsModified) $this->recordsModified = true;
        }
    }

    // Runs $callback without changing whether records were modified.
    public async function withoutAffectingStickiness<T>(
        (function(Connection): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $recordsModified = $this->recordsModified;
        try {
            return await $callback($this);
        } finally {
            $this->recordsModified = $recordsModified;
        }
    }

    // PostgreSQL alone has a direct connection beside a pooled one.
    public function hasDirectConnection(): bool {
        return false;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setReconnector(Reconnector $reconnector): this {
        $this->reconnector = $reconnector;
        return $this;
    }

    public async function reconnect(): Awaitable<void> {
        $reconnector = $this->reconnector;
        if ($reconnector is null)
            throw new LostConnectionException(
                'Lost connection and no reconnector available.',
            );
        await $reconnector($this);
        $this->missingConnection = false;
    }

    // Reopens the link when it was lost or dropped.
    public async function reconnectIfMissingConnection(): Awaitable<void> {
        if ($this->missingConnection) await $this->reconnect();
    }

    // Forgets the driver after a lost connection, so the next statement or
    // transaction reconnects, as Laravel does by nulling its PDO.
    protected function forgetLostConnection(): void {
        $this->missingConnection = true;
    }

    public function getQueryGrammar(): Query\Grammars\Grammar {
        $grammar = $this->queryGrammar;
        if ($grammar is null) {
            $grammar = $this->getDefaultQueryGrammar();
            $this->queryGrammar = $grammar;
        }
        return $grammar;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setQueryGrammar(Query\Grammars\Grammar $grammar): this {
        $this->queryGrammar = $grammar;
        return $this;
    }

    public function useDefaultQueryGrammar(): void {
        $this->queryGrammar = $this->getDefaultQueryGrammar();
    }

    protected function getDefaultQueryGrammar(): Query\Grammars\Grammar {
        return Query\Grammars\Grammar::for($this->dialect())
            ->setTablePrefix($this->tablePrefix);
    }

    public function getSchemaGrammar(): Schema\Grammars\Grammar {
        $grammar = $this->schemaGrammar;
        if ($grammar is null) {
            $grammar = $this->getDefaultSchemaGrammar();
            $this->schemaGrammar = $grammar;
        }
        return $grammar;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setSchemaGrammar(Schema\Grammars\Grammar $grammar): this {
        $this->schemaGrammar = $grammar;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function useDefaultSchemaGrammar(): void {
        $this->schemaGrammar = $this->getDefaultSchemaGrammar();
    }

    protected function getDefaultSchemaGrammar(): Schema\Grammars\Grammar {
        return Schema\Grammars\Grammar::for($this->dialect());
    }

    public function getPostProcessor(): Query\Processors\Processor {
        $processor = $this->postProcessor;
        if ($processor is null) {
            $processor = $this->getDefaultPostProcessor();
            $this->postProcessor = $processor;
        }
        return $processor;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function setPostProcessor(
        Query\Processors\Processor $processor,
    ): this {
        $this->postProcessor = $processor;
        return $this;
    }

    public function useDefaultPostProcessor(): void {
        $this->postProcessor = $this->getDefaultPostProcessor();
    }

    protected function getDefaultPostProcessor(): Query\Processors\Processor {
        return $this->dialect() === \Hacklar\Dialect::MYSQL
            ? new Query\Processors\MySqlProcessor()
            : new Query\Processors\SQLiteProcessor();
    }

    // A raw expression, as DB::raw() makes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function raw(\Hacklar\Sql $value): Query\Expression {
        return new Query\Expression($value);
    }

    // Bindings as the driver takes them: booleans as integers and dates in
    // the grammar's format.
    public function prepareBindings(
        vec<mixed> $bindings,
    ): vec<\HackCompat\Scalar> {
        $grammar = $this->getQueryGrammar();
        return Vec\map($bindings, $value ==> {
            if ($value is \DateTimeInterface)
                return (string)$value->format($grammar->getDateFormat());
            if ($value is bool) return $value ? 1 : 0;
            return \Hacklar\Value::scalar($value);
        });
    }

    // The driver that builds connections of a driver name, if registered.
    public static function getResolver(
        string $driver,
    ): ?ConnectionResolverCallback {
        return static::$resolvers[$driver] ?? null;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function resolverFor(
        string $driver,
        ConnectionResolverCallback $callback,
    ): void {
        static::$resolvers[$driver] = $callback;
    }

    // Laravel's commit IDs are MySQL GTIDs; other drivers have none.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function getLastCommitId(): Awaitable<string> {
        throw new \RuntimeException(
            'Commit IDs are not supported by this database connection.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function mergeCommitIds(
        vec<string> $values,
    ): Awaitable<string> {
        throw new \RuntimeException(
            'Commit IDs are not supported by this database connection.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function hasCommitId(
        string $value,
        int $wait = 0,
    ): Awaitable<bool> {
        throw new \RuntimeException(
            'Commit IDs are not supported by this database connection.',
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getEventDispatcher(
    ): ?\Illuminate\Events\Dispatcher<ConnectionDispatchedEvent> {
        return $this->events;
    }

    public function setEventDispatcher(
        \Illuminate\Events\Dispatcher<ConnectionDispatchedEvent> $events,
    ): this {
        $this->events = $events;
        $this->listenersPaused = false;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function unsetEventDispatcher(): void {
        if ($this->events is nonnull) $this->listenersPaused = true;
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

    protected function schedule<T>(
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

    protected function connection(): Connection {
        return $this;
    }

    protected function markBroken(): void {
        $this->broken = true;
    }

    // A transaction on this connection's driver whose driver errors become
    // query exceptions.
    protected function newTransactionScope(): \Hacklar\Transaction {
        $tx = new \Hacklar\Transaction($this->driver);
        $tx->mapErrorsWith(
            ($sql, $error) ==> $this->toQueryException($sql, $error),
        );
        // Statements inside the transaction are logged and fire
        // QueryExecuted, as every Laravel query does.
        $tx->onExecuted(async ($sql, $elapsed) ==> {
            $this->logQuery($sql, $elapsed);
            if ($this->events is nonnull)
                await $this->event(new Events\QueryExecuted(
                    $sql->text(),
                    $sql->bindings(),
                    $elapsed,
                    $this,
                ));
        });
        return $tx;
    }

    // Runs a statement on the connection, or in the transaction or scope
    // the current async context holds. While pretending, nothing runs.
    public async function execute(
        \Hacklar\Sql $sql,
    ): Awaitable<\HackCompat\QueryResult> {
        $pretended = $this->pretended;
        if ($pretended is nonnull) {
            $pretended[] = $this->entry($sql, 0.0);
            $this->pretended = $pretended;
            return shape('rows' => vec[], 'affected' => 0);
        }
        foreach ($this->beforeExecuting as $callback)
            $callback($sql, $this);
        await $this->reconnectIfMissingConnection();
        $sql = await $this->prepared($sql);
        $started = (float)\microtime(true);
        $result = await $this->run($sql);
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

    // Laravel's prepared(): fires StatementPrepared for the statement about
    // to run. There is no PDO statement or fetch mode to configure.
    protected async function prepared(
        \Hacklar\Sql $statement,
    ): Awaitable<\Hacklar\Sql> {
        if ($this->events is nonnull)
            await $this->event(new Events\StatementPrepared($this, $statement));
        return $statement;
    }

    // Runs the statement, mapping driver errors, and retries it once on a
    // fresh link when the connection was lost outside a transaction.
    protected async function run(
        \Hacklar\Sql $query,
    ): Awaitable<\HackCompat\QueryResult> {
        $this->latestReadWriteTypeUsed = $this->readWriteType ?? 'write';
        try {
            return await $this->runQueryCallback($query);
        } catch (QueryException $e) {
            return await $this->handleQueryException($e, $query);
        }
    }

    protected async function runQueryCallback(
        \Hacklar\Sql $query,
    ): Awaitable<\HackCompat\QueryResult> {
        $scope = \Hacklar\ConnectionContext::current($this->driver) ??
            $this->manualTransaction?->currentTransaction();
        try {
            // This connection logs the statement, so the scope does not.
            if ($scope is nonnull) return await $scope->execute($query, false);
            $driver = $this->driver;
            return await $this->schedule(() ==> $driver->execute($query));
        } catch (\Throwable $error) {
            throw $this->toQueryException($query, $error);
        }
    }

    // A driver error as Laravel's exception; other errors pass through.
    private function toQueryException(
        \Hacklar\Sql $sql,
        \Throwable $error,
    ): \Throwable {
        if (
            $error is QueryException ||
            !($error is \PDOException || $error is \AsyncMysqlException)
        ) return $error;
        $details = $this->getConnectionDetails();
        $mask = (
            $this->config['mask_bindings_in_exception_messages'] ?? false
        ) ===
            true;
        if ($this->isUniqueConstraintError($error)) {
            $parsed = $this->parseUniqueConstraintViolation($error);
            return (
                new UniqueConstraintViolationException(
                    $this->getNameWithReadWriteType(),
                    $sql->text(),
                    $sql->bindings(),
                    $error,
                    $details,
                    $this->latestReadWriteTypeUsed,
                    $mask,
                )
            )->setColumns($parsed['columns'])
                ->setIndex($parsed['index']);
        }
        return new QueryException(
            $this->getNameWithReadWriteType(),
            $sql->text(),
            $sql->bindings(),
            $error,
            $details,
            $this->latestReadWriteTypeUsed,
            $mask,
        );
    }

    protected async function handleQueryException(
        QueryException $e,
        \Hacklar\Sql $query,
    ): Awaitable<\HackCompat\QueryResult> {
        if ($this->transactionLevel() >= 1) throw $e;
        return await $this->tryAgainIfCausedByLostConnection($e, $query);
    }

    protected async function tryAgainIfCausedByLostConnection(
        QueryException $e,
        \Hacklar\Sql $query,
    ): Awaitable<\HackCompat\QueryResult> {
        // Queries run while reconnecting (from a reconnector or a
        // ConnectionEstablished listener) must not reconnect again.
        if ($this->reconnecting || !$this->causedByLostConnection($e))
            throw $e;
        $this->reconnecting = true;
        try {
            await $this->reconnect();
        } finally {
            $this->reconnecting = false;
        }
        return await $this->runQueryCallback($query);
    }

    // The unique index or columns a violation names, when the driver's
    // message says.
    protected function parseUniqueConstraintViolation(
        \Throwable $exception,
    ): shape('columns' => vec<string>, 'index' => ?string) {
        return shape('columns' => vec[], 'index' => null);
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

    protected function isUniqueConstraintError(\Throwable $exception): bool {
        return \Hacklar\SoftDeleteCreation::isDuplicateKey($exception);
    }

    public function getDriverTitle(): string {
        return
            $this->dialect() === \Hacklar\Dialect::MYSQL ? 'MySQL' : 'SQLite';
    }

    private function entry(\Hacklar\Sql $sql, float $time): QueryLogEntry {
        return shape(
            'query' => $sql->text(),
            'bindings' => $sql->bindings(),
            'time' => $time,
            'readWriteType' => $this->latestReadWriteTypeUsed,
        );
    }

    // Records a query that ran for $time milliseconds.
    // As in Laravel, the listeners and duration handlers run before the
    // query joins the query log.
    public function logQuery(\Hacklar\Sql $sql, float $time): void {
        $this->totalQueryDuration += $time;
        if (
            !C\is_empty($this->listeners) ||
            !C\is_empty($this->durationHandlers)
        ) {
            $event = new Events\QueryExecuted(
                $sql->text(),
                $sql->bindings(),
                $time,
                $this,
                $this->latestReadWriteTypeUsed,
            );
            if (!$this->listenersPaused)
                foreach ($this->listeners as $listener)
                    $listener($event);
            foreach ($this->durationHandlers as $index => $handler) {
                if (
                    $handler['fired'] ||
                    $this->totalQueryDuration <= $handler['threshold']
                ) continue;
                $this->durationHandlers[$index]['fired'] = true;
                $handler['handler']($this, $event);
            }
        }
        if ($this->loggingQueries)
            $this->queryLog[] = $this->entry($sql, $time);
    }

    // Laravel's listen(): the callback receives each QueryExecuted.
    public function listen(
        (function(Events\QueryExecuted): void) $callback,
    ): void {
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
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected async function withFreshQueryLog(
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
        if (!\mb_check_encoding($value, 'UTF-8'))
            throw new \RuntimeException(
                'Strings with invalid UTF-8 byte sequences cannot be escaped.',
            );
        return $this->escapeString($value);
    }

    // Laravel quotes with PDO::quote(): MySQL's escapes with backslashes
    // as mysql_real_escape_string() does, SQLite's doubles the quote.
    protected function escapeString(string $value): string {
        if ($this->dialect() === \Hacklar\Dialect::MYSQL)
            return "'".
                \HH\Lib\Str\replace_every($value, dict[
                    '\\' => '\\\\',
                    "'" => "\\'",
                    '"' => '\\"',
                    "\n" => '\\n',
                    "\r" => '\\r',
                    "\x1a" => '\\Z',
                ]).
                "'";
        return "'".\HH\Lib\Str\replace($value, "'", "''")."'";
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
    // Laravel's whenQueryingForLongerThan(): the handler receives the
    // connection and the QueryExecuted event that crossed the threshold,
    // in milliseconds. Laravel also takes a CarbonInterval or DateTime.
    public function whenQueryingForLongerThan(
        num $threshold,
        (function(Connection, Events\QueryExecuted): void) $handler,
    ): void {
        $this->durationHandlers[] = shape(
            'threshold' => (float)$threshold,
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

    // Runs a query on the read connection, or on this one when $useReadPdo
    // is false or reads are pinned here.
    public async function select(
        \Hacklar\Sql $query,
        bool $useReadPdo = true,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        if ($useReadPdo) {
            $reader = $this->readConnection();
            if ($reader !== $this) return await $reader->select($query, false);
        }
        $result = await $this->execute($query);
        return $result['rows'];
    }

    public function selectFromWriteConnection(
        \Hacklar\Sql $query,
    ): Awaitable<vec<\HackCompat\RawRow>> {
        return $this->select($query, false);
    }

    // Laravel's selectResultSets(): each result set of the query. The
    // drivers return one set per statement, so there is one.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function selectResultSets(
        \Hacklar\Sql $query,
        bool $useReadPdo = true,
    ): Awaitable<vec<vec<\HackCompat\RawRow>>> {
        if ($this->pretending()) return vec[];
        return vec[await $this->select($query, $useReadPdo)];
    }

    // Laravel's table(): the typed query builder of a model's table, on
    // this connection, aliased when $as is given.
    public function table<TFields, TInsert, TUpdate, TModel, TRelations>(
        class<\Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        >> $model,
        ?string $as = null,
    ): \Illuminate\Database\Eloquent\Builder<TFields, TModel, TRelations> {
        return $this->query($model)->from($as);
    }

    // Laravel's query(): a fresh typed query builder for the model's table.
    public function query<TFields, TInsert, TUpdate, TModel, TRelations>(
        class<\Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        >> $model,
    ): \Illuminate\Database\Eloquent\Builder<TFields, TModel, TRelations> {
        $db = new \Hacklar\ReadWriteConnection(
            $this,
            $this->readPdo,
            $this->getConfig('sticky') === true,
        );
        return (new $model($db))->newQuery();
    }

    // Streams the rows of a query. The driver returns the whole result,
    // so the rows are read before the first is yielded.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function cursor(
        \Hacklar\Sql $query,
    ): AsyncGenerator<int, \HackCompat\RawRow, void> {
        foreach (await $this->select($query) as $index => $row)
            yield $index => $row;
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

    // The configured driver name, or the dialect's.
    public function getDriverName(): string {
        $driver = $this->config['driver'] ?? null;
        if ($driver is string) return $driver;
        return
            $this->dialect() === \Hacklar\Dialect::MYSQL ? 'mysql' : 'sqlite';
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
        $current = \Hacklar\ConnectionContext::current($this->driver) ??
            $this->manualTransaction?->currentTransaction();
        if ($current is nonnull) return $callback($current);
        return $this->schedule(() ==> {
            $scope = (new \Hacklar\ConnectionScope($this->driver))
                ->mapErrorsWith(
                    ($sql, $error) ==> $this->toQueryException($sql, $error),
                );
            return \Hacklar\ConnectionContext::using(
                $this->driver,
                $scope,
                () ==> self::scoped($scope, $callback),
            );
        });
    }

    // Forgets the open transaction levels, as Laravel's does when it drops
    // the PDO, and closes the driver.
    public async function disconnect(): Awaitable<void> {
        await $this->transactionsManager?->rollback($this->getName(), 0);
        $this->manualTransaction = null;
        $this->manualSavepoints = vec[];
        await $this->close();
        $this->forgetLostConnection();
    }

    // The number of open connections to the server; SQLite has none.
    public async function threadCount(): Awaitable<?int> {
        $query = $this->getQueryGrammar()->compileThreadCount();
        if ($query is null) return null;
        $row = await $this->selectOne($query);
        $value = $row['Value'] ?? null;
        return $value is null ? null : \Hacklar\Value::integer($value);
    }

    // The database server's version, as the write connection reports it.
    public async function getServerVersion(): Awaitable<string> {
        $rows = await $this->selectFromWriteConnection(
            $this->dialect() === \Hacklar\Dialect::MYSQL
                ? \Hacklar\Sql::raw('SELECT VERSION()')
                : \Hacklar\Sql::raw('SELECT sqlite_version()'),
        );
        $version = C\first($rows[0] ?? dict[]);
        return $version is string ? $version : '';
    }

    // Laravel's schema builder for this connection's driver.
    public function getSchemaBuilder(): Schema\Builder {
        return $this->dialect() === \Hacklar\Dialect::MYSQL
            ? new Schema\MySqlBuilder($this)
            : new Schema\SQLiteBuilder($this);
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

    // Laravel's __clone: the clone gets its own grammars, so a table prefix
    // set on it does not change the original's.
    public function __clone(): void {
        $this->useDefaultQueryGrammar();
        if ($this->schemaGrammar is nonnull) $this->useDefaultSchemaGrammar();
    }
}
