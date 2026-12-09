namespace Illuminate\Database;

/**
 * Laravel's ConnectionInterface. Statements are \Hacklar\Sql values that
 * carry their bindings, and the methods are async. table() takes the
 * model class, whose generated builder is its table's typed query builder.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel contract. */
interface ConnectionInterface {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function raw(\Hacklar\Sql $value): Query\Expression;
    public function selectOne(
        \Hacklar\Sql $query,
    ): Awaitable<?\HackCompat\RawRow>;
    public function scalar(\Hacklar\Sql $query): Awaitable<mixed>;
    public function select(
        \Hacklar\Sql $query,
    ): Awaitable<vec<\HackCompat\RawRow>>;
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function cursor(
        \Hacklar\Sql $query,
    ): AsyncGenerator<int, \HackCompat\RawRow, void>;
    public function insert(\Hacklar\Sql $query): Awaitable<bool>;
    public function update(\Hacklar\Sql $query): Awaitable<int>;
    public function delete(\Hacklar\Sql $query): Awaitable<int>;
    public function statement(\Hacklar\Sql $query): Awaitable<bool>;
    public function affectingStatement(\Hacklar\Sql $query): Awaitable<int>;
    public function unprepared(\Hacklar\Sql $query): Awaitable<bool>;
    public function prepareBindings(
        vec<mixed> $bindings,
    ): vec<\HackCompat\Scalar>;
    public function transaction<T>(
        (function(\Hacklar\Transaction): Awaitable<T>) $callback,
        int $attempts = 1,
        bool $immediate = false,
    ): Awaitable<T>;
    public function beginTransaction(): Awaitable<void>;
    public function commit(): Awaitable<void>;
    public function rollBack(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?int $toLevel = null,
    ): Awaitable<void>;
    public function transactionLevel(): int;
    public function pretend(
        (function(Connection): Awaitable<void>) $callback,
    ): Awaitable<vec<QueryLogEntry>>;
    public function getDatabaseName(): string;
    public function table<TFields, TInsert, TUpdate, TModel, TRelations>(
        class<\Illuminate\Database\Eloquent\Model<
            TFields,
            TInsert,
            TUpdate,
            TModel,
            TRelations,
        >> $model,
        ?string $as = null,
    ): \Illuminate\Database\Eloquent\Builder<TFields, TModel, TRelations>;
}
