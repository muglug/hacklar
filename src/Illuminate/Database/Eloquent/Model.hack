namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Dict, Keyset, Regex, Str, Vec};
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Database\Eloquent\Attributes\Scope as LocalScope;

<<__ConsistentConstruct>>
abstract class Model<TFields, TInsert, TUpdate, TModel, TRelations>
    implements
        Arrayable<string, mixed>,
        \JsonSerializable,
        \Illuminate\Contracts\Broadcasting\HasBroadcastChannel,
        \Illuminate\Contracts\Routing\UrlRoutable,
        \Illuminate\Contracts\Queue\QueueableEntity,
        \HackCompat\Database\EloquentModel,
        \HackCompat\Database\HasRelations<TRelations> {
    use \Illuminate\Database\Eloquent\Concerns\GuardsAttributes;
    use \Illuminate\Database\Eloquent\Concerns\HasAttributes<TFields>;
    use \Illuminate\Database\Eloquent\Concerns\HasEvents<TModel>;
    use \Illuminate\Database\Eloquent\Concerns\HasGlobalScopes<
        TFields,
        TModel,
        TRelations,
    >;
    use \Illuminate\Database\Eloquent\Concerns\HasRelationships<
        TModel,
        TRelations,
    >;
    use \Illuminate\Database\Eloquent\Concerns\HasTimestamps<TFields>;
    use \Illuminate\Database\Eloquent\Concerns\HidesAttributes;
    use \Illuminate\Database\Eloquent\Concerns\HasUniqueIds;
    use \Illuminate\Database\Eloquent\Concerns\PreventsCircularRecursion;
    use \Illuminate\Database\Eloquent\Concerns\TransformsToResource;
    use \HackCompat\Database\ForwardsModelQueries<
        TFields,
        TModel,
        TRelations,
        TInsert,
        TUpdate,
    >;
    use \Illuminate\Support\Traits\Conditionable;

    private static dict<string, ?\HH\ClassAttribute> $classAttributes = dict[];
    private static dict<string, bool> $usesDefaultAttributes = dict[];
    protected vec<string> $refreshes = vec[];
    protected static bool $isBroadcasting = true;

    protected static bool $modelsShouldPreventSilentlyDiscardingAttributes =
        false;
    protected static ?(function(
        nonnull,
        vec<string>,
        MassAssignmentException,
    ): void) $discardedAttributeViolationCallback = null;

    public bool $wasRecentlyCreated = false;
    protected bool $incrementing = true;
    protected string $keyType = 'int';
    protected int $perPage = 15;
    const vec<string> INSTANCE_UPDATE_FIELDS = vec[];
    const vec<string> INSTANCE_PRIMARY_KEY = vec[];

    public function __construct(protected \Hacklar\Executor $connection) {
        $this->bootHasGlobalScopes();
        static::bootHasEvents();
        $this->bootIfNotBooted();
        $this->initializeTraits();
        $this->initializeModelAttributes();
        $this->mergeDefaultAttributes();
    }

    // Laravel's initializeTraits calls each trait's initialize<Trait>()
    // method by name; here the model's traits are initialized explicitly,
    // and models with more traits override this calling the parent.
    protected function initializeTraits(): void {
        $this->initializeGuardsAttributes();
        $this->initializeHasRelationships();
        $this->initializeHasTimestamps();
        $this->initializeHidesAttributes();
        $this->initializeHasAttributes();
    }

    // Laravel's resolveClassAttribute: the first attribute of the type on
    // the class, its traits or its parents, cached per class. Reading the
    // property is left to the caller, which gets the typed attribute.
    protected static function resolveClassAttribute<
        <<__Enforceable>> reify TAttribute as \HH\ClassAttribute,
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    >(?class<mixed> $class = null): ?TAttribute {
        $class ??= static::class;
        $attributeClass = \HH\ReifiedGenerics\get_class_from_type<TAttribute>();
        $key = \HH\class_to_classname($class).
            '@'.
            \HH\class_to_classname($attributeClass);
        if (C\contains_key(self::$classAttributes, $key))
            return self::$classAttributes[$key] as ?TAttribute;
        $found = null;
        $reflection = new \ReflectionClass($class);
        while ($reflection is \ReflectionClass && $found is null) {
            $found = $reflection->getAttributeClass($attributeClass);
            foreach ($reflection->getTraits() as $trait) {
                $found ??= $trait->getAttributeClass($attributeClass);
            }
            $reflection = $reflection->getParentClass();
        }
        self::$classAttributes[$key] = $found;
        return $found;
    }

    // Applies the class attributes Laravel reads when a model is
    // constructed: Connection, Table, WithoutIncrementing, Refreshes,
    // Hidden, Visible, Fillable, Guarded, Unguarded, DateFormat,
    // WithoutTimestamps and Touches. The table name itself is the generated
    // getTable(), since bin/models generates a model per table.
    public function initializeModelAttributes(): void {
        $connection = static::resolveClassAttribute<Attributes\Connection>();
        if ($connection is nonnull && $this->connectionName is null)
            $this->connectionName = $connection->name;
        $table = static::resolveClassAttribute<Attributes\Table>();
        $tableKeyType = $table?->keyType;
        if ($this->keyType === 'int' && $tableKeyType is nonnull)
            $this->keyType = $tableKeyType;
        $tableIncrementing = $table?->incrementing;
        if (
            static::resolveClassAttribute<Attributes\WithoutIncrementing>()
                is nonnull
        ) {
            $this->incrementing = false;
        } else if ($tableIncrementing is nonnull) {
            $this->incrementing = $tableIncrementing;
        } else if ($table?->key === false) {
            $this->incrementing = false;
        }
        if (C\is_empty($this->refreshes))
            $this->refreshes = static::resolveClassAttribute<
                Attributes\Refreshes,
            >()?->columns ??
                vec[];
        $this->mergeHidden(
            static::resolveClassAttribute<Attributes\Hidden>()?->columns ??
                vec[],
        );
        $this->mergeVisible(
            static::resolveClassAttribute<Attributes\Visible>()?->columns ??
                vec[],
        );
        $fillable = static::resolveClassAttribute<Attributes\Fillable>();
        if ($fillable is nonnull) {
            // The schema allowlist is the default here, where Laravel's is
            // empty, so the attribute replaces it rather than merging.
            if ($this->fillable is null) {
                $this->fillable($fillable->columns);
            } else {
                $this->mergeFillable($fillable->columns);
            }
        }
        if ($this->guarded is null) {
            if (
                static::resolveClassAttribute<Attributes\Unguarded>() is nonnull
            ) {
                $this->guard(vec[]);
            } else {
                $guarded = static::resolveClassAttribute<Attributes\Guarded>();
                if ($guarded is nonnull) $this->guard($guarded->columns);
            }
        }
        $this->dateFormat ??=
            static::resolveClassAttribute<Attributes\DateFormat>()?->format ??
            $table?->dateFormat;
        if ($this->timestamps) {
            if (
                static::resolveClassAttribute<Attributes\WithoutTimestamps>()
                    is nonnull
            ) {
                $this->timestamps = false;
            } else {
                $this->timestamps = $table?->timestamps ?? true;
            }
        }
        if (C\is_empty($this->touches))
            $this->touches = static::resolveClassAttribute<Attributes\Touches>()
                ?->relations ??
                vec[];
    }

    // A model using HasDefaultAttributes starts with its defaults(), as
    // Laravel's mergeDefaultAttributes.
    protected function mergeDefaultAttributes(): void {
        $class = static::class;
        if (!C\contains_key(self::$usesDefaultAttributes, $class)) {
            $uses = false;
            $reflection = new \ReflectionClass(static::class);
            while ($reflection is \ReflectionClass && !$uses) {
                $uses = C\contains(
                    $reflection->getTraitNames(),
                    nameof Concerns\HasDefaultAttributes,
                );
                $reflection = $reflection->getParentClass();
            }
            self::$usesDefaultAttributes[$class] = $uses;
        }
        if (!self::$usesDefaultAttributes[$class]) return;
        foreach ($this->defaults() as $key => $value)
            $this->setRawAttribute($key, $value);
    }

    // The default attribute values of a model using HasDefaultAttributes.
    protected function defaults(): dict<string, \HackCompat\Scalar> {
        return dict[];
    }

    // A new, unsaved instance of the concrete model on the executor.
    <<__NeedsConcrete>>
    public static function newModelOn(\Hacklar\Executor $db): this {
        return new static($db);
    }

    // Laravel's newInstance: an instance of this model on the same
    // connection with the given attributes. Generated models with inserts
    // fill the attributes through their typed insert shape, which applies
    // mass assignment; this base version sets them raw.
    public function newInstance(
        dict<string, mixed> $attributes = dict[],
        bool $exists = false,
    ): this {
        $model = new static($this->connection);
        $model->exists = $exists;
        $model->connectionName = $this->connectionName;
        foreach ($attributes as $key => $value)
            $model->setRawAttribute(
                $key,
                \Hacklar\Value::scalar($value is bool ? (int)$value : $value),
            );
        if ($exists) $model->syncOriginal();
        return $model;
    }

    public function fill(TUpdate $attributes): this {
        throw new \LogicException('Model does not support mass assignment');
    }

    protected function fillForUpdate(TUpdate $_attributes): keyset<string> {
        throw new \LogicException('Model does not support instance updates');
    }

    public function forceFill(TUpdate $attributes): this {
        return static::unguarded(() ==> $this->fill($attributes));
    }

    public static function preventSilentlyDiscardingAttributes(
        bool $value = true,
    ): void {
        static::$modelsShouldPreventSilentlyDiscardingAttributes = $value;
    }

    public static function preventsSilentlyDiscardingAttributes(): bool {
        return static::$modelsShouldPreventSilentlyDiscardingAttributes;
    }

    protected static bool $modelsShouldPreventAccessingMissingAttributes =
        false;
    protected static ?(function(
        nonnull,
        string,
        MissingAttributeException,
    ): void) $missingAttributeViolationCallback = null;

    public static function preventAccessingMissingAttributes(
        bool $value = true,
    ): void {
        static::$modelsShouldPreventAccessingMissingAttributes = $value;
    }

    public static function preventsAccessingMissingAttributes(): bool {
        return static::$modelsShouldPreventAccessingMissingAttributes;
    }

    public static function handleMissingAttributeViolationUsing(
        ?(function(nonnull, string, MissingAttributeException): void) $callback,
    ): void {
        static::$missingAttributeViolationCallback = $callback;
    }

    public static function shouldBeStrict(bool $shouldBeStrict = true): void {
        static::preventLazyLoading($shouldBeStrict);
        static::preventSilentlyDiscardingAttributes($shouldBeStrict);
        static::preventAccessingMissingAttributes($shouldBeStrict);
    }

    <<__Override>>
    protected function throwMissingAttributeExceptionIfApplicable(
        string $key,
    ): void {
        if (!$this->checksMissingAttributes()) return;
        $exception = new MissingAttributeException($this, $key);
        $callback = static::$missingAttributeViolationCallback;
        if ($callback is null) throw $exception;
        $callback($this, $key, $exception);
    }

    private function checksMissingAttributes(): bool {
        return $this->exists &&
            !$this->wasRecentlyCreated &&
            static::preventsAccessingMissingAttributes();
    }

    // Whether a missing attribute goes to the violation handler instead of
    // throwing.
    protected function missingAttributeIsReported(): bool {
        return $this->checksMissingAttributes() &&
            static::$missingAttributeViolationCallback is nonnull;
    }

    public static function handleDiscardedAttributeViolationUsing(
        ?(function(
            nonnull,
            vec<string>,
            MassAssignmentException,
        ): void) $callback,
    ): void {
        static::$discardedAttributeViolationCallback = $callback;
    }

    protected function fillAttributes(
        dict<arraykey, mixed> $attributes,
        (function(string): void) $assign,
    ): keyset<string> {
        $totallyGuarded = $this->totallyGuarded();
        $fillable = $this->fillableFromArray($attributes);
        $assigned = keyset[];
        foreach ($fillable as $name => $_) {
            $key = $name as string;
            if ($this->isFillable($key)) {
                $assign($key);
                $assigned[] = $key;
            } else if (
                $totallyGuarded ||
                static::preventsSilentlyDiscardingAttributes()
            ) {
                $this->handleDiscardedAttributeViolation(
                    vec[$key],
                    'Add ['.
                    $key.
                    '] to fillable property to allow mass assignment on ['.
                    \get_class($this).
                    '].',
                );
            }
        }

        if (
            C\count($attributes) !== C\count($fillable) &&
            static::preventsSilentlyDiscardingAttributes()
        ) {
            $keys = Vec\map(
                Vec\diff(Vec\keys($attributes), Vec\keys($fillable)),
                $key ==> $key as string,
            );
            $this->handleDiscardedAttributeViolation(
                $keys,
                'Add fillable property ['.
                Str\join($keys, ', ').
                '] to allow mass assignment on ['.
                \get_class($this).
                '].',
            );
        }
        return $assigned;
    }

    private function handleDiscardedAttributeViolation(
        vec<string> $keys,
        string $message,
    ): void {
        $exception = new MassAssignmentException($message);
        $callback = static::$discardedAttributeViolationCallback;
        if ($callback is null) throw $exception;
        $callback($this, $keys, $exception);
    }

    protected function upsertWithTimestamps(
        class<Builder<TFields, TModel, TRelations>> $query,
        dict<string, \HackCompat\Scalar> $row,
        dict<string, \HackCompat\Scalar> $changes,
    ): Awaitable<int> {
        list($rows, $updated) =
            \Hacklar\Writes::prepareUpsertRows($this, $query, vec[$row]);
        if ($updated is nonnull && !C\contains_key($changes, $updated)) {
            return \Hacklar\Writes::upsertWithIncoming(
                $this->connection,
                $query::TABLE,
                $rows[0],
                $changes,
                $updated,
            );
        }
        return \Hacklar\Writes::insert(
            $this->connection,
            $query::TABLE,
            $rows,
            C\is_empty($changes) ? null : $changes,
        );
    }

    protected async function performInsert(): Awaitable<void> {
        throw new \LogicException('Model does not support instance inserts');
    }

    protected async function performUpdate(
        dict<string, \HackCompat\Scalar> $_attributes,
    ): Awaitable<?\HackCompat\RawRow> {
        throw new \LogicException('Model does not support instance updates');
    }

    protected async function performDeleteOnModel(): Awaitable<void> {
        throw new \LogicException('Model does not support instance deletion');
    }

    // Laravel's fresh($with): the model's stored row read again on the write
    // connection, with the given relations eager loaded; null when the model
    // was never saved or its row is gone.
    public async function fresh(
        \HH\EnumClass\Label<TRelations, \Hacklar\EagerLoad<TModel>> ...$with
    ): Awaitable<?this> {
        if (!$this->exists) return null;
        $row = await $this->readStoredRow($this->newQueryWithoutScopes());
        if ($row is null) return null;
        $fresh = await $this->newFromBuilder($row);
        if (!C\is_empty($with)) await $fresh->load(...$with);
        return $fresh;
    }

    public function hasNamedScope(string $scope): bool {
        return \method_exists($this, 'scope'.Str\capitalize($scope)) ||
            static::isScopeMethodWithAttribute($scope);
    }

    protected static function isScopeMethodWithAttribute(string $method): bool {
        $class = new \ReflectionClass(static::class);
        if (!$class->hasMethod($method)) return false;
        $reflected = $class->getMethod($method);
        return !$reflected->isPrivate() &&
            $reflected->getAttributeClass(LocalScope::class) is nonnull;
    }

    public function registerGlobalScopes<
        TBuilder as Builder<TFields, TModel, TRelations>,
    >(TBuilder $builder): TBuilder {
        foreach ($this->getGlobalScopes() as $identifier => $scope)
            $builder->withGlobalScope($identifier, $scope);
        return $builder;
    }

    public function getPerPage(): int {
        return $this->perPage;
    }

    public function setPerPage(int $perPage)[write_props]: this {
        $this->perPage = $perPage;
        return $this;
    }

    public function getPersistenceKeyColumns(): vec<string> {
        return static::INSTANCE_PRIMARY_KEY;
    }

    public function getConnection(): \Hacklar\Executor {
        return $this->connection;
    }

    // The connection name a model class reads from when it has no executor,
    // as Laravel's $connection property; null means the resolver's default.
    const ?string CONNECTION = null;
    protected static ?\Illuminate\Database\ConnectionResolverInterface
        $resolver = null;
    protected ?string $connectionName = null;

    public function getConnectionName(): ?string {
        return $this->connectionName ?? static::connectionFor();
    }

    // Switches the model to the named connection from the resolver.
    public function setConnection(?string $name): this {
        $this->connectionName = $name;
        $this->connection = static::resolveConnection($name);
        return $this;
    }

    public static function resolveConnection(
        ?string $connection = null,
    ): \Hacklar\Executor {
        $resolver = static::$resolver;
        if ($resolver is null)
            throw new \LogicException('No database connection resolver is set');
        return $resolver->connection($connection);
    }

    public static function getConnectionResolver(
    ): ?\Illuminate\Database\ConnectionResolverInterface {
        return static::$resolver;
    }

    public static function setConnectionResolver(
        \Illuminate\Database\ConnectionResolverInterface $resolver,
    ): void {
        static::$resolver = $resolver;
    }

    public static function unsetConnectionResolver(): void {
        static::$resolver = null;
    }

    // A new query on the class's resolved connection, for the static builder
    // calls Laravel forwards through __callStatic.
    <<__NeedsConcrete>>
    protected static function forwardedQuery(
    ): Builder<TFields, TModel, TRelations> {
        return (new static(static::resolveConnection(static::connectionFor())))
            ->newQuery();
    }

    // Laravel's query(): a new query on the class's resolved connection.
    // Generated models narrow the builder and take an optional executor.
    <<__NeedsConcrete>>
    public static function query(): Builder<TFields, TModel, TRelations> {
        return static::forwardedQuery();
    }

    // Laravel's all(): every model of the class.
    <<__NeedsConcrete>>
    public static function all(): Awaitable<vec<TModel>> {
        return static::forwardedQuery()->get();
    }

    // Laravel's on(): a query on the named connection.
    <<__NeedsConcrete>>
    public static function on(
        ?string $connection = null,
    ): Builder<TFields, TModel, TRelations> {
        return (new static(static::resolveConnection($connection)))
            ->setConnection($connection)
            ->newQuery();
    }

    // Laravel's onWriteConnection(): a query that reads from the write
    // connection.
    <<__NeedsConcrete>>
    public static function onWriteConnection(
    ): Builder<TFields, TModel, TRelations> {
        return static::forwardedQuery()->useWritePdo();
    }

    // Laravel's newBaseQueryBuilder: a base query on the model's table and
    // connection.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function newBaseQueryBuilder(
    ): \Illuminate\Database\Query\Builder<TFields> {
        return $this->newModelQuery()->toBase();
    }

    // Laravel's newEloquentBuilder. Laravel wraps a base query in the class
    // the UseEloquentBuilder attribute names; generated models build their
    // typed query class, so this returns the model's unscoped query.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function newEloquentBuilder(): Builder<TFields, TModel, TRelations> {
        return $this->newModelQuery();
    }

    protected bool $escapeWhenCastingToString = false;

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function escapeWhenCastingToString(bool $escape = true): this {
        $this->escapeWhenCastingToString = $escape;
        return $this;
    }

    public function __toString(): string {
        return $this->escapeWhenCastingToString
            ? \HackCompat\View\e($this->toJson())
            : $this->toJson();
    }

    protected static bool $modelsShouldAutomaticallyEagerLoadRelationships =
        false;

    // Laravel's automaticallyEagerLoadRelationships: queries mark their
    // models' collections for relationship autoloading.
    public static function automaticallyEagerLoadRelationships(
        bool $value = true,
    ): void {
        self::$modelsShouldAutomaticallyEagerLoadRelationships = $value;
    }

    public static function isAutomaticallyEagerLoadingRelationships(): bool {
        return self::$modelsShouldAutomaticallyEagerLoadRelationships;
    }

    // The class's connection name: its Connection attribute or CONNECTION.
    protected static function connectionFor(): ?string {
        return static::resolveClassAttribute<Attributes\Connection>()?->name ??
            static::CONNECTION;
    }

    public function toArray(): dict<string, mixed> {
        return $this->arrayWithAncestors(keyset[]);
    }

    public function jsonSerialize(): mixed {
        return $this->toArray();
    }

    public function toJson(int $options = 0): string {
        $error = null;
        $json = \json_encode_with_error(
            $this->jsonSerialize(),
            inout $error,
            $options,
        );
        if ($error is nonnull)
            throw JsonEncodingException::forModel(
                nameof static,
                $this->getKey(),
                $error[1],
            );
        return (string)$json;
    }

    public function toPrettyJson(int $options = 0): string {
        return $this->toJson(\JSON_PRETTY_PRINT | $options);
    }

    // Generated per model: the query builders with and without global scopes.
    abstract public function newQuery(): Builder<TFields, TModel, TRelations>;
    abstract public function newModelQuery(
    ): Builder<TFields, TModel, TRelations>;
    abstract public function newQueryWithoutScopes(
    ): Builder<TFields, TModel, TRelations>;
    abstract public function newQueryWithoutScope(
        GlobalScopeKey<TFields, TModel, TRelations> $scope,
    ): Builder<TFields, TModel, TRelations>;
    abstract public function newQueryWithoutRelationships(
    ): Builder<TFields, TModel, TRelations>;
    abstract protected function setKeysForSaveQuery(): \Hacklar\Sql;

    // The single primary key column. Generated models with one key override
    // this; Laravel has no composite keys, so those models throw.
    public function getKeyName(): string {
        $keys = static::INSTANCE_PRIMARY_KEY;
        if (C\count($keys) !== 1)
            throw new \LogicException(
                (nameof static).' does not have a single primary key',
            );
        return $keys[0];
    }

    public function getKey(): mixed {
        return $this->getAttributes()[$this->getKeyName()] ?? null;
    }

    // ModelInspector's relations; bin/models lists each generated
    // relation, which Laravel finds by reflection.
    public function relationDefinitions(): vec<ModelRelationInfo> {
        return vec[];
    }

    // ModelInspector's events: the custom model events, which Laravel
    // lists with their event classes.
    public function getDispatchedEventNames(): vec<string> {
        return Vec\keys($this->dispatchesEvents());
    }

    // ModelInspector's observers: the listeners per model event, which
    // Laravel reads from the event dispatcher.
    public function getEventListenerCounts(): dict<string, int> {
        return Dict\map(
            static::getModelEventListeners()[nameof static] ?? dict[],
            $listeners ==> C\count($listeners),
        );
    }

    // Whether BroadcastsEvents models broadcast their events.
    public static function isBroadcasting(): bool {
        return self::$isBroadcasting;
    }

    // Runs the callback without broadcasting model events. The callback is
    // async, so the flag stays off until it finishes.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public static async function withoutBroadcasting<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $isBroadcasting = self::$isBroadcasting;
        self::$isBroadcasting = false;
        try {
            return await $callback();
        } finally {
            self::$isBroadcasting = $isBroadcasting;
        }
    }

    public function broadcastChannelRoute(): string {
        $class = \get_class($this);
        return Str\replace($class, '\\', '.').
            '.{'.
            \Illuminate\Support\Str::camel(
                Str\split($class, '\\') |> C\lastx($$),
            ).
            '}';
    }

    public function broadcastChannel(): string {
        $key = $this->getKey();
        return Str\replace(\get_class($this), '\\', '.').
            '.'.
            ($key is arraykey ? (string)$key : '');
    }

    // The key the stored row had when loaded, so a changed key still
    // updates the right row.
    protected function getKeyForSaveQuery(): mixed {
        $original = $this->getRawOriginal()[$this->getKeyName()] ?? null;
        $key = $this->getKey();
        // Prefer the typed key while it still matches the driver's raw value.
        if ($original is null || (string)$original === (string)$key)
            return $key;
        return $original;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function getKeyForSelectQuery(): mixed {
        return $this->getKeyForSaveQuery();
    }

    // The SoftDeletes trait overrides this.
    public static function isSoftDeletable(): bool {
        return false;
    }

    public function getQualifiedKeyName(): string {
        return $this->getTable().'.'.$this->getKeyName();
    }

    // A key column filled by HasUuids or HasUlids is a non-incrementing
    // string, as Laravel's HasUniqueStringIds overrides these.
    public function getKeyType(): string {
        if (C\contains($this->uniqueIds(), $this->getKeyName()))
            return 'string';
        return $this->keyType;
    }

    public function setKeyType(string $type): this {
        $this->keyType = $type;
        return $this;
    }

    public function getIncrementing(): bool {
        if (C\contains($this->uniqueIds(), $this->getKeyName())) return false;
        return $this->incrementing;
    }

    public function setIncrementing(bool $value): this {
        $this->incrementing = $value;
        return $this;
    }

    // The default foreign key name for this model, such as "posts_id".
    public function getForeignKey(): string {
        $class = nameof static;
        $base = Str\contains($class, '\\')
            ? Str\slice($class, (int)Str\search_last($class, '\\') + 1)
            : $class;
        $snake =
            Str\lowercase(Regex\replace($base, re"/(.)(?=[A-Z])/", '\\1_'));
        return $snake.'_'.$this->getKeyName();
    }

    public function getRouteKeyName(): string {
        return static::resolveClassAttribute<Attributes\RouteKey>()?->key ??
            $this->getKeyName();
    }

    public function getRouteKey(): mixed {
        $name = $this->getRouteKeyName();
        // Generated models type the primary key through getKey().
        if ($name === $this->getKeyName()) return $this->getKey();
        return $this->getAttributes()[$name] ?? null;
    }

    // Whether $model is the same stored row: same key, table and connection.
    public function is(mixed $model): bool {
        return $model is Model<_, _, _, _, _> &&
            $this->getKey() !== null &&
            $this->getKey() === $model->getKey() &&
            $this->getTable() === $model->getTable() &&
            /* HAKANA_IGNORE[StrictObjectEquality] Laravel compares connections; executors have identity. */
            $this->connection === $model->getConnection();
    }

    public function isNot(mixed $model): bool {
        return !$this->is($model);
    }

    // An unsaved copy without the primary key and timestamps, carrying the
    // loaded relations, after the "replicating" event.
    public async function replicate(
        ?vec<string> $except = null,
    ): Awaitable<this> {
        $instance = $this->replicateQuietly($except);
        await $instance->dispatchModelEvent('replicating', false);
        return $instance;
    }

    public function replicateQuietly(?vec<string> $except = null): this {
        $skip = keyset(static::INSTANCE_PRIMARY_KEY);
        foreach (
            vec[$this->getCreatedAtColumn(), $this->getUpdatedAtColumn()] as
                $column
        )
            if ($column is nonnull) $skip[] = $column;
        foreach ($except ?? vec[] as $column)
            $skip[] = $column;
        $instance = new static($this->connection);
        $instance->setRawAttributes(
            Dict\filter_keys(
                $this->getAttributes(),
                $key ==> !C\contains_key($skip, $key),
            ),
        );
        $instance->relations = $this->relations;
        return $instance;
    }

    // save() inside a transaction on the model's connection.
    public function saveOrFail(): Awaitable<bool> {
        return $this->transaction(() ==> $this->save());
    }

    public function updateOrFail(TUpdate $attributes): Awaitable<bool> {
        return $this->transaction(() ==> $this->update($attributes));
    }

    public async function deleteOrFail(): Awaitable<?bool> {
        if (!$this->exists) return false;
        return await $this->transaction(() ==> $this->delete());
    }

    private function transaction<T>(
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        $db = $this->connection;
        if ($db is \Illuminate\Database\Connection)
            return $db->transaction($_ ==> $work());
        if ($db is \Hacklar\ReadWriteConnection)
            return $db->transaction($_ ==> $work());
        if ($db is \Hacklar\SavepointExecutor)
            return $db->withSavepointIfNeeded($work);
        return $work();
    }

    public function relationsToArray(): dict<string, mixed> {
        return $this->relationsWithAncestors(
            keyset[\spl_object_hash($this) as string],
        );
    }

    protected function getArrayableRelations(): dict<string, mixed> {
        return $this->getArrayableItems($this->getRelations());
    }

    private function arrayWithAncestors(
        keyset<string> $ancestors,
    ): dict<string, mixed> {
        $attributes = $this->attributesToArray();
        $identity = \spl_object_hash($this) as string;
        if (C\contains($ancestors, $identity)) return $attributes;

        $ancestors[] = $identity;
        return
            Dict\merge($attributes, $this->relationsWithAncestors($ancestors));
    }

    private function relationsWithAncestors(
        keyset<string> $ancestors,
    ): dict<string, mixed> {
        $relations = dict[];
        foreach ($this->getArrayableRelations() as $name => $value) {
            $key = static::$snakeAttributes
                ? self::snakeRelationName($name)
                : $name;
            if ($value is null) {
                $relations[$key] = null;
                continue;
            }
            $array = $value is vec<_>
                ? self::arrayableRelationItems($value, $ancestors)
                : self::arrayableRelation($value, $ancestors);
            if ($array is nonnull) $relations[$key] = $array;
        }
        return $relations;
    }

    private static function arrayableRelationItems(
        vec<mixed> $values,
        keyset<string> $ancestors,
    ): ?vec<?dict<arraykey, mixed>> {
        $items = vec[];
        foreach ($values as $value) {
            $array = self::arrayableRelation($value, $ancestors);
            if ($value is nonnull && $array is null) return null;
            $items[] = $array;
        }
        return $items;
    }

    private static function arrayableRelation(
        mixed $value,
        keyset<string> $ancestors,
    ): ?dict<arraykey, mixed> {
        if ($value is \Hacklar\MorphTarget) $value = $value->relatedModel();
        if ($value is Model<_, _, _, _, _>)
            return $value->arrayWithAncestors($ancestors);
        return $value is Arrayable<_, _> ? $value->toArray() : null;
    }

    private static function snakeRelationName(string $name): string {
        $capitalized = Str\capitalize_words($name, " \t\r\n\f\v");
        $words = Regex\replace($capitalized, re'/\s+/u', '');
        return Str\lowercase(Regex\replace($words, re'/(.)(?=[A-Z])/u', '$1_'));
    }

    public function getAggregate<T>(
        \Hacklar\RelationAggregate<TModel, T> $projection,
    ): T {
        $alias = $projection->alias();
        $selected = $this->relationAggregateValues[$alias] ?? null;
        invariant(
            $selected is nonnull,
            'Relation aggregate %s was not projected',
            $alias,
        );
        return $projection->read($selected['raw']);
    }

    public function newFromBuilder(
        \HackCompat\RawRow $attributes,
    ): Awaitable<this> {
        return $this->newFromBuilderWithAggregates($attributes, dict[]);
    }

    public async function newFromBuilderWithAggregates(
        \HackCompat\RawRow $attributes,
        \Hacklar\RelationAggregateValues $aggregates,
    ): Awaitable<this> {
        $model = new static($this->connection);
        $model->exists = true;
        $model->setRawAttributes($attributes, true);
        $model->relationAggregateValues = $aggregates;
        await $model->dispatchModelEvent('retrieved', false);
        return $model;
    }

    public function saveQuietly(): Awaitable<bool> {
        return static::withoutEvents(() ==> $this->save());
    }

    public async function save(): Awaitable<bool> {
        if ($this->exists) return await $this->saveExisting(null);
        if (!await $this->dispatchModelEvent('saving')) return false;
        if (!await $this->dispatchModelEvent('creating')) return false;
        if ($this->usesTimestamps()) $this->updateTimestamps();
        if ($this->usesUniqueIds()) $this->setUniqueIds();
        $this->hashCastAttributes(false);
        await $this->performInsert();
        $this->exists = true;
        $this->wasRecentlyCreated = true;
        await $this->dispatchModelEvent('created', false);
        await $this->finishSave();
        return true;
    }

    // Laravel's finishSave: the saved event, the owners' timestamps and a
    // fresh original state.
    protected async function finishSave(): Awaitable<void> {
        await $this->dispatchModelEvent('saved', false);
        await $this->touchOwners();
        $this->syncOriginal();
    }

    // Laravel's saveOrIgnore: inserts the new model unless the insert
    // conflicts, and reports whether it was saved.
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public async function saveOrIgnore(
        ?vec<string> $uniqueBy = null,
    ): Awaitable<bool> {
        if ($this->exists)
            throw new \LogicException(
                'Cannot use saveOrIgnore on an existing model.',
            );
        $this->mergeAttributesFromCachedCasts();
        if (!await $this->dispatchModelEvent('saving')) return false;
        $saved = await $this->performInsertOrIgnore($uniqueBy);
        if ($saved) await $this->finishSave();
        return $saved;
    }

    protected async function performInsertOrIgnore(
        ?vec<string> $uniqueBy,
    ): Awaitable<bool> {
        if ($this->usesUniqueIds()) $this->setUniqueIds();
        if (!await $this->dispatchModelEvent('creating')) return false;
        if ($this->usesTimestamps()) $this->updateTimestamps();
        $this->hashCastAttributes(false);
        $attributes = $this->getAttributesForInsert();
        if (C\is_empty($attributes)) return true;
        $returning = Vec\unique(Vec\concat(
            static::INSTANCE_PRIMARY_KEY,
            Vec\keys(static::PUBLIC_ATTRIBUTE_DEFAULTS),
            Vec\keys($attributes),
        ));
        $result = await $this->connection->execute(
            $this->newModelQuery()
                ->getGrammar()
                ->compileInsertOrIgnoreReturning(
                    $this->getTable(),
                    vec[$attributes],
                    $returning,
                    $uniqueBy,
                ),
        );
        $row = C\first($result['rows']);
        if ($row is null) return false;
        $this->setRawAttributes(Dict\merge($attributes, $row));
        $this->exists = true;
        $this->wasRecentlyCreated = true;
        await $this->refreshSavedAttributes();
        await $this->dispatchModelEvent('created', false);
        return true;
    }

    // Laravel's insertAndSetId: inserts the attributes and sets the
    // generated key.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected async function insertAndSetId(
        dict<string, \HackCompat\Scalar> $attributes,
    ): Awaitable<void> {
        $id = await \Hacklar\Writes::insert(
            $this->connection,
            $this->getTable(),
            vec[$attributes],
        );
        $this->setRawAttribute($this->getKeyName(), $id);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isDateAttribute(string $key): bool {
        return \HH\Lib\C\contains($this->getDates(), $key) ||
            $this->isDateCastable($key);
    }

    public function increment<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
        ?TUpdate $extra = null,
    ): Awaitable<?int> {
        return $this->incrementOrDecrement($column, $amount, $extra, 1);
    }

    public function decrement<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
        ?TUpdate $extra = null,
    ): Awaitable<?int> {
        return $this->incrementOrDecrement($column, $amount, $extra, -1);
    }

    public function incrementQuietly<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TUpdate $extra = null,
    ): Awaitable<?int> {
        return static::withoutEvents(
            () ==> $this->increment($column, $amount, $extra),
        );
    }

    public function decrementQuietly<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TUpdate $extra = null,
    ): Awaitable<?int> {
        return static::withoutEvents(
            () ==> $this->decrement($column, $amount, $extra),
        );
    }

    // Updates the stored row's column and the extra columns, then this
    // instance's values, as Laravel does; only a stored model can be
    // incremented here, because Laravel's unsaved case updates every row in
    // the table.
    protected async function incrementOrDecrement<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount,
        ?TUpdate $extra,
        int $sign,
    ): Awaitable<?int> {
        invariant($this->exists, 'Only a stored model can be incremented');
        $name = $this->column($column)->name();
        $current = self::storedNumber($this->getAttributes()[$name] ?? null);
        $next = ($current is num ? $current : 0) + $sign * $amount;
        $this->setRawAttribute($name, $next is int ? $next : (float)$next);
        $written = $this->fillExtra($extra);
        $written[] = $name;
        if (!await $this->dispatchModelEvent('updating')) return null;
        $affected =
            await $this->stepStoredColumn($column, $amount, $sign, $extra);
        $this->syncWrittenChanges(
            Dict\select_keys($this->getAttributes(), $written),
        );
        await $this->dispatchModelEvent('updated', false);
        $this->syncOriginalAttribute($name);
        return $affected;
    }

    // Laravel's forceFill($extra) before an increment: the names of the
    // extra columns it set.
    private function fillExtra(?TUpdate $extra): keyset<string> {
        if ($extra is null) return keyset[];
        return static::unguarded(() ==> $this->fillForUpdate($extra));
    }

    // The stored row's UPDATE for increment() and decrement(). Generated
    // models (bin/models) override it to pass the extra columns to their
    // query, whose TUpdate is the model's update shape only there; a model
    // without instance updates has no extra columns.
    protected function stepStoredColumn<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount,
        int $sign,
        ?TUpdate $extra,
    ): Awaitable<int> {
        invariant($extra is null, 'Model does not support instance updates');
        $query = $this->newQueryWithoutScopes()
            ->whereRaw($this->setKeysForSaveQuery());
        return $sign > 0
            ? $query->increment($column, $amount)
            : $query->decrement($column, $amount);
    }

    // Adjusts several numeric columns in one UPDATE, as Laravel's
    // incrementEach does, then the raw attributes.
    public function incrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        ?TUpdate $extra = null,
    ): Awaitable<?int> {
        return $this->incrementOrDecrementEach($columns, $extra, 1);
    }

    public function decrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        ?TUpdate $extra = null,
    ): Awaitable<?int> {
        return $this->incrementOrDecrementEach($columns, $extra, -1);
    }

    public function incrementEachQuietly(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TUpdate $extra = null,
    ): Awaitable<?int> {
        return static::withoutEvents(
            () ==> $this->incrementEach($columns, $extra),
        );
    }

    public function decrementEachQuietly(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TUpdate $extra = null,
    ): Awaitable<?int> {
        return static::withoutEvents(
            () ==> $this->decrementEach($columns, $extra),
        );
    }

    protected async function incrementOrDecrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        ?TUpdate $extra,
        int $sign,
    ): Awaitable<?int> {
        invariant($this->exists, 'Only a stored model can be incremented');
        // Like Laravel, the attributes change before the updating event and
        // only the written columns are synced afterwards, so other pending
        // edits stay dirty.
        $adjusted = keyset[];
        foreach ($columns as list($column, $amount)) {
            $name = $column->name();
            $current =
                self::storedNumber($this->getAttributes()[$name] ?? null);
            $next = ($current is num ? $current : 0) + $sign * $amount;
            $this->setRawAttribute($name, $next is int ? $next : (float)$next);
            $adjusted[] = $name;
        }
        $written = Keyset\union($adjusted, $this->fillExtra($extra));
        if (!await $this->dispatchModelEvent('updating')) return null;
        $affected = await $this->stepStoredColumns($columns, $sign, $extra);
        $this->syncWrittenChanges(
            Dict\select_keys($this->getAttributes(), $written),
        );
        await $this->dispatchModelEvent('updated', false);
        foreach ($adjusted as $name)
            $this->syncOriginalAttribute($name);
        return $affected;
    }

    // The stored row's UPDATE for incrementEach() and decrementEach();
    // generated models override it as they do stepStoredColumn().
    protected function stepStoredColumns(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        int $sign,
        ?TUpdate $extra,
    ): Awaitable<int> {
        invariant($extra is null, 'Model does not support instance updates');
        $query = $this->newQueryWithoutScopes()
            ->whereRaw($this->setKeysForSaveQuery());
        return $sign > 0
            ? $query->incrementEach($columns)
            : $query->decrementEach($columns);
    }

    // Drivers may return stored numbers as strings.
    private static function storedNumber(mixed $current): mixed {
        if ($current is string && \is_numeric($current))
            return \HH\Lib\Str\contains($current, '.') ||
                \HH\Lib\Str\contains(\HH\Lib\Str\lowercase($current), 'e')
                ? (float)$current
                : (int)$current;
        return $current;
    }

    public function updateQuietly(TUpdate $attributes): Awaitable<bool> {
        return static::withoutEvents(() ==> $this->update($attributes));
    }

    public async function update(TUpdate $attributes): Awaitable<bool> {
        if (!$this->exists) return false;
        return await $this->saveExisting($this->fillForUpdate($attributes));
    }

    protected async function saveExisting(
        ?keyset<string> $selected,
        keyset<string> $frameworkColumns = keyset[],
    ): Awaitable<bool> {
        if (!await $this->dispatchModelEvent('saving')) return false;
        $this->hashCastAttributes(true);
        $whole = $selected is null;
        $writable = keyset(static::INSTANCE_UPDATE_FIELDS);
        if ($selected is null) {
            $selected = $writable;
            foreach (static::INSTANCE_PRIMARY_KEY as $key)
                unset($selected[$key]);
            unset($selected['id']);
            unset($selected['created_at']);
            $created = $this->getCreatedAtColumn();
            if ($created is nonnull) unset($selected[$created]);
        }
        foreach ($frameworkColumns as $column) {
            $writable[] = $column;
            $selected[] = $column;
        }
        if (C\is_empty($writable) && $this->isDirty())
            throw
                new \LogicException('Model does not support instance updates');
        $persisted = null;
        if (!C\is_empty($selected)) {
            if (!await $this->dispatchModelEvent('updating')) return false;
            $updated = $this->getUpdatedAtColumn();
            if (
                $updated is nonnull &&
                C\contains($writable, $updated) &&
                (!$whole || C\contains($selected, $updated)) &&
                $this->usesTimestamps() &&
                ($whole || !C\contains($selected, $updated))
            ) {
                $this->setUpdatedAt($this->freshTimestamp());
                $selected[] = $updated;
            }
            $attributes = $this->getAttributes();
            $persisted = dict[];
            foreach ($writable as $key) {
                if (
                    C\contains($selected, $key) &&
                    C\contains_key($attributes, $key)
                )
                    $persisted[$key] = $attributes[$key];
            }
            $row = await $this->performUpdate($persisted);
            if ($row is null)
                throw new \OutOfBoundsException('Model record does not exist');
            if ($whole) {
                $this->setRawAttributes($row);
                $persisted = $this->getAttributes();
                $this->syncChanges();
            } else {
                foreach ($persisted as $key => $_) {
                    invariant(
                        C\contains_key($row, $key),
                        'Stored row omitted %s',
                        $key,
                    );
                    $value = \Hacklar\Value::scalar($row[$key]);
                    $this->setRawAttribute($key, $value);
                    $persisted[$key] = $value;
                }
                $this->syncWrittenChanges($persisted);
            }
            await $this->dispatchModelEvent('updated', false);
        }
        await $this->dispatchModelEvent('saved', false);
        if ($persisted is nonnull && !C\is_empty($persisted))
            await $this->touchOwners();
        if ($persisted is nonnull)
            $this->syncPersistedAttributes($persisted, $whole);
        return true;
    }

    protected function deletesPermanently(): bool {
        return true;
    }

    // Hydrate only fields returned by a successful scoped update.
    public function syncStoredAttributes(
        dict<string, \HackCompat\Scalar> $attributes,
    ): void {
        invariant($this->exists, 'Stored attributes require a persisted model');
        foreach ($attributes as $name => $value)
            $this->setRawAttribute($name, $value);
        $this->syncWrittenChanges($attributes);
        $this->syncPersistedAttributes($attributes, false);
    }

    // Laravel's Model::forceDelete deletes; SoftDeletes overrides it.
    public function forceDelete(): Awaitable<?bool> {
        return $this->delete();
    }

    public function forceDeleteQuietly(): Awaitable<?bool> {
        return static::withoutEvents(() ==> $this->forceDelete());
    }

    // Touches the relations named in $touches or the Touches attribute,
    // then their own touched relations. Relations are named as their
    // generated labels are, and resolved through queueableRelation().
    public async function touchOwners(): Awaitable<void> {
        $touched = $this->getTouchedRelations();
        if (C\is_empty($touched)) return;
        await $this->withoutRecursionAsync(
            'touchOwners',
            async () ==> {
                foreach ($touched as $name) {
                    $relation = $this->queueableRelation($name);
                    if ($relation is null)
                        throw RelationNotFoundException::make($this, $name);
                    // A loaded relation is touched as loaded, as Laravel
                    // reads $this->$relation; a morphTo target is unwrapped
                    // to its model.
                    $loaded = $this->relations[$name] ?? null;
                    if ($loaded is nonnull) {
                        $value = $loaded['value'];
                        $models = $value is null
                            ? vec[]
                            : (
                                $value is Traversable<_>
                                    ? vec($value)
                                    : vec[$value]
                            );
                    } else {
                        $models = await $relation->relatedModelsFor(
                            $this->modelForRelations(),
                        );
                    }
                    foreach ($models as $related) {
                        if ($related is \Hacklar\MorphTarget)
                            $related = $related->relatedModel();
                        if (!$related is Model<_, _, _, _, _>) continue;
                        if (!$related->usesTimestamps()) continue;
                        if (static::isIgnoringTouch(\get_class($related)))
                            continue;
                        // Saving the related model touches its owners.
                        await $related->touch();
                    }
                }
            },
            async () ==> {},
        );
    }

    public function deleteQuietly(): Awaitable<?bool> {
        return static::withoutEvents(() ==> $this->delete());
    }

    public async function delete(): Awaitable<?bool> {
        if (!$this->exists) return null;
        if (!await $this->dispatchModelEvent('deleting')) return false;
        await $this->touchOwners();
        await $this->performDeleteOnModel();
        if ($this->deletesPermanently()) $this->exists = false;
        await $this->dispatchModelEvent('deleted', false);
        return true;
    }

    // Laravel's refreshForUpdate: refresh() reading the row FOR UPDATE.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function refreshForUpdate(): Awaitable<this> {
        if (!$this->exists) return $this;
        return await $this->refreshUsingQuery(
            $this->newQueryWithoutScopes()->lockForUpdate(),
        );
    }

    // Reloads the attributes from the model's row in the query, on the
    // write connection, then reloads the loaded relations.
    protected async function refreshUsingQuery(
        Builder<TFields, TModel, TRelations> $query,
    ): Awaitable<this> {
        $row = await $this->readStoredRow($query);
        if ($row is null)
            throw new \OutOfBoundsException('Model record does not exist');
        $this->setRawAttributes($row, true);
        await $this->reloadRelations();
        $this->syncOriginal();
        return $this;
    }

    // Laravel's refreshSavedAttributes: reloads the $refreshes columns,
    // which the database sets, after a write.
    protected async function refreshSavedAttributes(): Awaitable<void> {
        if (C\is_empty($this->refreshes)) return;
        $row = await $this->readStoredRow($this->newQueryWithoutScopes());
        if ($row is null)
            throw new \OutOfBoundsException('Model record does not exist');
        $this->setRawAttributes(Dict\merge(
            $this->getAttributes(),
            Dict\select_keys($row, $this->refreshes),
        ));
    }

    private async function readStoredRow(
        Builder<TFields, TModel, TRelations> $query,
    ): Awaitable<?\HackCompat\RawRow> {
        $sql = $this->setKeysForSelectQuery($query)->limit(1)->toSql();
        $result = await \Hacklar\ReadWriteConnection::read(
            $this->connection,
            $sql,
            true,
        );
        return C\first($result['rows']);
    }

    // Laravel's setKeysForSelectQuery: the query constrained to this model's
    // stored key.
    protected function setKeysForSelectQuery(
        Builder<TFields, TModel, TRelations> $query,
    ): Builder<TFields, TModel, TRelations> {
        return $query->whereRaw($this->setKeysForSaveQuery());
    }

    public async function refresh(): Awaitable<this> {
        if (!$this->exists) return $this;
        $fresh = await $this->fresh();
        if ($fresh is null)
            throw new \OutOfBoundsException('Model record does not exist');
        $this->setRawAttributes($fresh->getAttributes(), true);
        await $this->reloadRelations();
        return $this;
    }

    private static keyset<string> $booted = keyset[];
    private static keyset<string> $booting = keyset[];
    private static dict<string, vec<(function(): void)>> $bootedCallbacks =
        dict[];
    private static dict<
        string,
        dict<string, (function(\HackCompat\Database\EloquentModel): mixed)>,
    > $relationResolvers = dict[];

    // Laravel's bootIfNotBooted: the first model of a class runs booting(),
    // boot() and booted(), then the whenBooted() callbacks. Laravel also
    // fires the eloquent.booting and eloquent.booted events, which are left
    // out: model events are dispatched asynchronously and a constructor is
    // synchronous.
    protected function bootIfNotBooted(): void {
        $class = nameof static;
        if (C\contains_key(self::$booted, $class)) return;
        if (C\contains_key(self::$booting, $class))
            throw new \LogicException(
                'The ['.
                nameof self.
                '::bootIfNotBooted] method may not be called on model ['.
                $class.
                '] while it is being booted.',
            );
        self::$booting[] = $class;
        try {
            static::booting();
            static::boot();
        } finally {
            unset(self::$booting[$class]);
        }
        self::$booted[] = $class;
        static::booted();
        foreach (self::$bootedCallbacks[$class] ?? vec[] as $callback)
            $callback();
    }

    // Runs before the class boots; models override it.
    protected static function booting(): void {}

    // Laravel's boot calls each trait's boot<Trait>() method by name; here
    // the traits that boot do so explicitly, and models override boot()
    // calling parent::boot().
    <<__NeedsConcrete>>
    protected static function boot(): void {
        static::bootTraits();
    }

    // Laravel's bootTraits calls each trait's boot<Trait>() method by name;
    // here the model's booting traits are listed explicitly.
    <<__NeedsConcrete>>
    protected static function bootTraits(): void {
        static::bootHasEvents();
    }

    // Runs after the class boots; models override it to register events.
    protected static function booted(): void {}

    // Queues a callback to run when the class finishes booting, as Laravel
    // does: one queued after the class has booted runs only if
    // clearBootedModels() makes it boot again.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected static function whenBooted((function(): void) $callback): void {
        $class = nameof static;
        self::$bootedCallbacks[$class] ??= vec[];
        self::$bootedCallbacks[$class][] = $callback;
    }

    // Forgets which classes have booted, so each boots again.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function clearBootedModels(): void {
        self::$booted = keyset[];
        self::$bootedCallbacks = dict[];
        self::$classAttributes = dict[];
        static::clearGlobalScopes();
    }

    // Laravel's resolveRelationUsing: a relation defined at runtime. The
    // callback receives the model; Laravel binds it as $this and calls it
    // through __call, which Hack has no equivalent of, so the caller asks
    // relationResolver() for it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public static function resolveRelationUsing(
        string $name,
        (function(\HackCompat\Database\EloquentModel): mixed) $callback,
    ): void {
        $class = nameof static;
        self::$relationResolvers[$class] ??= dict[];
        self::$relationResolvers[$class][$name] = $callback;
    }

    // The runtime relation registered for the class or one of its parents.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function relationResolver(string $class, string $key): ?(function(
        \HackCompat\Database\EloquentModel,
    ): mixed) {
        $resolver = self::$relationResolvers[$class][$key] ?? null;
        if ($resolver is nonnull) return $resolver;
        $parent = \get_parent_class($class);
        return
            $parent is string ? $this->relationResolver($parent, $key) : null;
    }

    // Laravel's destroy: loads the models with the given keys and deletes
    // each one, so their events fire; returns how many were deleted.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    <<__NeedsConcrete>>
    public static async function destroy(
        \HackCompat\Scalar ...$ids
    ): Awaitable<int> {
        $model = new static(static::resolveConnection(static::connectionFor()));
        return await $model->destroyModels($model->newQuery(), $ids, false);
    }

    // destroy() for force deletes, including soft-deleted models.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    <<__NeedsConcrete>>
    public static async function forceDestroy(
        \HackCompat\Scalar ...$ids
    ): Awaitable<int> {
        $model = new static(static::resolveConnection(static::connectionFor()));
        $query = $model->newQuery();
        if (static::isSoftDeletable())
            $query->withoutGlobalScope(nameof SoftDeletingScope);
        return await $model->destroyModels($query, $ids, true);
    }

    private async function destroyModels(
        Builder<TFields, TModel, TRelations> $query,
        vec<\HackCompat\Scalar> $ids,
        bool $force,
    ): Awaitable<int> {
        if (C\is_empty($ids)) return 0;
        $key = $this->getKeyName();
        // Laravel's whereIn on the key.
        $models = await $query
            ->whereRaw(\Hacklar\Sql::inList($key, $ids))
            ->get();
        $count = 0;
        foreach ($models as $found) {
            invariant($found is Model<_, _, _, _, _>, 'Queries hydrate models');
            $deleted = await (
                $force ? $found->forceDelete() : $found->delete()
            );
            if ($deleted === true) $count++;
        }
        return $count;
    }

    // Saves the model and every loaded related model, recursively.
    public function push(): Awaitable<bool> {
        return $this->withoutRecursionAsync(
            'push',
            async () ==> {
                if (!await $this->save()) return false;
                foreach ($this->getRelations() as $value) {
                    $models = $value is Traversable<_> ? $value : vec[$value];
                    foreach ($models as $model) {
                        if (!$model is Model<_, _, _, _, _>) continue;
                        if (!await $model->push()) return false;
                    }
                }
                return true;
            },
            async () ==> true,
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function pushQuietly(): Awaitable<bool> {
        return static::withoutEvents(() ==> $this->push());
    }

    // Laravel's loadAggregate: projects relation aggregates onto the loaded
    // model, as withAggregate() does on a query. Laravel names the relation
    // and column as strings; here each projection is the typed
    // RelationAggregate a relation label builds, read with getAggregate().
    public async function loadAggregate(
        \Hacklar\RelationAggregate<TModel, mixed> ...$relations
    ): Awaitable<this> {
        $key = $this->getKey();
        if (
            !$this->exists ||
            C\is_empty($relations) ||
            !($key is int || $key is float || $key is string)
        )
            return $this;
        $loaded = await $this->newModelQuery()
            ->whereKey($key)
            ->withAggregate(...$relations)
            ->first();
        if ($loaded is Model<_, _, _, _, _>)
            $this->relationAggregateValues = Dict\merge(
                $this->relationAggregateValues,
                $loaded->relationAggregateValues,
            );
        return $this;
    }

    // Laravel's Collection::loadAggregate query: the aggregates of every
    // model in one query on their keys, without global scopes, copied onto
    // each model.
    public async function loadAggregateForModels(
        vec<Model<TFields, TInsert, TUpdate, TModel, TRelations>> $models,
        \Hacklar\RelationAggregate<TModel, mixed> ...$relations
    ): Awaitable<void> {
        $keys = vec[];
        foreach ($models as $model) {
            $key = $model->getKey();
            if ($model->exists && ($key is int || $key is string))
                $keys[] = $key;
        }
        if (C\is_empty($keys) || C\is_empty($relations)) return;
        $loaded = await $this->newModelQuery()
            ->whereRaw(
                \Hacklar\Sql::inList($this->getKeyName(), Vec\unique($keys)),
            )
            ->withAggregate(...$relations)
            ->get();
        $aggregates = dict[];
        foreach ($loaded as $row) {
            if (!($row is Model<_, _, _, _, _>)) continue;
            $key = $row->getKey();
            if ($key is int || $key is string)
                $aggregates[$key] = $row->relationAggregateValues;
        }
        foreach ($models as $model) {
            $key = $model->getKey();
            if (!($key is int || $key is string)) continue;
            $values = $aggregates[$key] ?? null;
            if ($values is null) continue;
            $model->relationAggregateValues =
                Dict\merge($model->relationAggregateValues, $values);
        }
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function loadCount(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelation<TModel>>
            ...$relations
    ): Awaitable<this> {
        $relations =
            \HH\Lib\Vec\map($relations, $label ==> static::relation($label));
        return $this->loadAggregate(
            ...Vec\map($relations, $relation ==> $relation->count())
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function loadExists(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelation<TModel>>
            ...$relations
    ): Awaitable<this> {
        $relations =
            \HH\Lib\Vec\map($relations, $label ==> static::relation($label));
        return $this->loadAggregate(
            ...Vec\map($relations, $relation ==> $relation->exists())
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function loadSum<TRelatedFields, TRelated, TRelatedRelations, TResult, T as ?num>(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this> {
        $relations = static::relation($relations);
        return $this->loadAggregate($relations->sum($column));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function loadAvg<TRelatedFields, TRelated, TRelatedRelations, TResult, T as ?num>(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this> {
        $relations = static::relation($relations);
        return $this->loadAggregate($relations->avg($column));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function loadMin<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this> {
        $relations = static::relation($relations);
        return $this->loadAggregate($relations->min($column));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function loadMax<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<TRelations, \Hacklar\AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TRelatedFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this> {
        $relations = static::relation($relations);
        return $this->loadAggregate($relations->max($column));
    }

    // Laravel's loadMorph: loads relations on the morph-to relation's
    // related model when the target picks it, loading the relation first if
    // it is missing. Laravel maps each morph class to its relations in one
    // call; here the target picks one morph type, one call per type.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorph<
        TValue,
        TRelated as \HackCompat\Database\HasRelations<TRelatedRelations>,
        TRelatedRelations,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<TRelatedRelations, \Hacklar\EagerLoad<TRelated>>
            ...$relations
    ): Awaitable<this> {
        $related = await $this->morphTargets($relation, $target);
        $model = C\first($related);
        if ($model is nonnull)
            await (new \Hacklar\EagerLoadState())
                ->loadSelections(
                    $this->getConnection(),
                    $related,
                    Vec\map($relations, $label ==> $model::relation($label)),
                );
        return $this;
    }

    private function morphTargets<TValue, TRelated>(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
    ): Awaitable<vec<TRelated>> {
        return static::relation($relation)->morphTargets(
            $this->getConnection(),
            vec[$this->modelForRelations()],
            $target,
        );
    }

    // Laravel's loadMorphAggregate: relation aggregates on the related model
    // of the morph type the target picks.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorphAggregate<
        TValue,
        TRelatedFields,
        TRelatedInsert,
        TRelatedUpdate,
        TRelated as Model<
            TRelatedFields,
            TRelatedInsert,
            TRelatedUpdate,
            TRelated,
            TRelatedRelations,
        >,
        TRelatedRelations,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \Hacklar\RelationAggregate<TRelated, mixed> ...$projections
    ): Awaitable<this> {
        foreach (await $this->morphTargets($relation, $target) as $model)
            await $model->loadAggregate(...$projections);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorphCount<
        TValue,
        TRelatedFields,
        TRelatedInsert,
        TRelatedUpdate,
        TRelated as Model<
            TRelatedFields,
            TRelatedInsert,
            TRelatedUpdate,
            TRelated,
            TRelatedRelations,
        >,
        TRelatedRelations,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<
            TRelatedRelations,
            \Hacklar\AggregateRelation<TRelated>,
        > ...$relations
    ): Awaitable<this> {
        foreach (await $this->morphTargets($relation, $target) as $model)
            await $model->loadAggregate(
                ...Vec\map(
                    $relations,
                    $label ==> $model::relation($label)
                        ->count(),
                )
            );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorphSum<
        TValue,
        TRelatedFields,
        TRelatedInsert,
        TRelatedUpdate,
        TRelated as Model<
            TRelatedFields,
            TRelatedInsert,
            TRelatedUpdate,
            TRelated,
            TRelatedRelations,
        >,
        TRelatedRelations,
        TOtherFields,
        TOther,
        TOtherRelations,
        TResult,
        T as ?num,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<TRelatedRelations, \Hacklar\AggregateRelationLabel<
            TRelated,
            TOtherFields,
            TOther,
            TOtherRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TOtherFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this> {
        foreach (await $this->morphTargets($relation, $target) as $model)
            await $model->loadAggregate(
                $model::relation($relations)->sum($column),
            );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorphAvg<
        TValue,
        TRelatedFields,
        TRelatedInsert,
        TRelatedUpdate,
        TRelated as Model<
            TRelatedFields,
            TRelatedInsert,
            TRelatedUpdate,
            TRelated,
            TRelatedRelations,
        >,
        TRelatedRelations,
        TOtherFields,
        TOther,
        TOtherRelations,
        TResult,
        T as ?num,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<TRelatedRelations, \Hacklar\AggregateRelationLabel<
            TRelated,
            TOtherFields,
            TOther,
            TOtherRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TOtherFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this> {
        foreach (await $this->morphTargets($relation, $target) as $model)
            await $model->loadAggregate(
                $model::relation($relations)->avg($column),
            );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorphMin<
        TValue,
        TRelatedFields,
        TRelatedInsert,
        TRelatedUpdate,
        TRelated as Model<
            TRelatedFields,
            TRelatedInsert,
            TRelatedUpdate,
            TRelated,
            TRelatedRelations,
        >,
        TRelatedRelations,
        TOtherFields,
        TOther,
        TOtherRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<TRelatedRelations, \Hacklar\AggregateRelationLabel<
            TRelated,
            TOtherFields,
            TOther,
            TOtherRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TOtherFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this> {
        foreach (await $this->morphTargets($relation, $target) as $model)
            await $model->loadAggregate(
                $model::relation($relations)->min($column),
            );
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function loadMorphMax<
        TValue,
        TRelatedFields,
        TRelatedInsert,
        TRelatedUpdate,
        TRelated as Model<
            TRelatedFields,
            TRelatedInsert,
            TRelatedUpdate,
            TRelated,
            TRelatedRelations,
        >,
        TRelatedRelations,
        TOtherFields,
        TOther,
        TOtherRelations,
        TResult,
        T as \HackCompat\Scalar,
    >(
        \HH\EnumClass\Label<
            TRelations,
            \Hacklar\MorphToRelationLabel<TModel, TValue>,
        > $relation,
        (function(TValue): ?TRelated) $target,
        \HH\EnumClass\Label<TRelatedRelations, \Hacklar\AggregateRelationLabel<
            TRelated,
            TOtherFields,
            TOther,
            TOtherRelations,
            TResult,
        >> $relations,
        \HH\MemberOf<TOtherFields, \Hacklar\Column<T>> $column,
    ): Awaitable<this> {
        foreach (await $this->morphTargets($relation, $target) as $model)
            await $model->loadAggregate(
                $model::relation($relations)->max($column),
            );
        return $this;
    }

    // Laravel's ArrayAccess methods, by attribute name: the stored attribute
    // (decoded for public attributes), else a loaded relation's value. Hack
    // checks index syntax on objects, so these are plain methods, and
    // offsetSet() stores the value as given, without mutators or casts.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetExists(string $offset): bool {
        return $this->offsetGet($offset) is nonnull;
    }

    public function offsetGet(string $offset): mixed {
        if (C\contains_key($this->getAttributes(), $offset))
            return $this->getAttributeByName($offset);
        return $this->getRelations()[$offset] ?? null;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetSet(string $offset, mixed $value): void {
        $this->setRawAttribute(
            $offset,
            \Hacklar\Value::scalar($value is bool ? (int)$value : $value),
        );
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function offsetUnset(string $offset): void {
        $attributes = $this->getAttributes();
        if (C\contains_key($attributes, $offset)) {
            unset($attributes[$offset]);
            $this->setRawAttributes($attributes);
        }
        if (C\contains_key($this->relations, $offset))
            unset($this->relations[$offset]);
    }

    // Runs the callback without touching the owners of this class's models.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public static function withoutTouching<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        return static::withoutTouchingOn(vec[static::class], $callback);
    }

    public static function withoutTouchingOn<T>(
        vec<string> $models,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        return \HackCompat\Database\TouchContext::without($models, $callback);
    }

    // Whether touches of the class are suppressed. Laravel also reports
    // classes without timestamps as ignored; touchOwners() checks the
    // related model's usesTimestamps() itself.
    public static function isIgnoringTouch(?string $class = null): bool {
        return
            \HackCompat\Database\TouchContext::ignores($class ?? static::class);
    }

    // Laravel's resolveRouteBinding: the model whose route key, or the given
    // column, holds the value.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveRouteBinding(
        mixed $value,
        ?string $field = null,
    ): Awaitable<?TModel> {
        return $this
            ->resolveRouteBindingQuery($this->newQuery(), $value, $field)
            ->first();
    }

    // Constrains the query to the route key, or the given column. A value
    // that is not a scalar matches nothing.
    public function resolveRouteBindingQuery(
        Builder<TFields, TModel, TRelations> $query,
        mixed $value,
        ?string $field = null,
    ): Builder<TFields, TModel, TRelations> {
        $column = $field ?? $this->getRouteKeyName();
        if (!($value is int || $value is float || $value is string))
            return $query->whereRaw(\Hacklar\Sql::raw('1 = 0'));
        return $query->whereRaw(
            \Hacklar\Sql::compare($column, \Hacklar\Comparison::EQ, $value),
        );
    }

    // Laravel's resolveChildRouteBinding: the related model of one of this
    // model's relations whose route key, or the given column, holds the
    // value. Laravel names the relation by a string it calls as a method;
    // here the caller passes the relation itself ($user->posts()).
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveChildRouteBinding<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TParent,
        TRelatedQuery as Builder<TRelatedFields, TRelated, TRelatedRelations>,
        TResult,
    >(
        Relations\Relation<
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TParent,
            TRelatedQuery,
            TResult,
        > $childType,
        mixed $value,
        ?string $field,
    ): Awaitable<?TRelated> {
        return $this->resolveChildRouteBindingQuery($childType, $value, $field)
            ->first();
    }

    // resolveChildRouteBinding() that also matches soft-deleted models.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveSoftDeletableChildRouteBinding<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TParent,
        TRelatedQuery as Builder<TRelatedFields, TRelated, TRelatedRelations>,
        TResult,
    >(
        Relations\Relation<
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TParent,
            TRelatedQuery,
            TResult,
        > $childType,
        mixed $value,
        ?string $field,
    ): Awaitable<?TRelated> {
        return $this->resolveChildRouteBindingQuery($childType, $value, $field)
            ->withoutGlobalScope(nameof SoftDeletingScope)
            ->first();
    }

    // The relation's query constrained to the route key of the related
    // model, or the given column; qualified with the related table for
    // relations that join another table, as Laravel does.
    protected function resolveChildRouteBindingQuery<
        TRelatedFields,
        TRelated,
        TRelatedRelations,
        TParent,
        TRelatedQuery as Builder<TRelatedFields, TRelated, TRelatedRelations>,
        TResult,
    >(
        Relations\Relation<
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TParent,
            TRelatedQuery,
            TResult,
        > $childType,
        mixed $value,
        ?string $field,
    ): TRelatedQuery {
        $related = $childType->getRelated();
        invariant(
            $related is Model<_, _, _, _, _>,
            'Expected a related Eloquent model',
        );
        $field ??= $related->getRouteKeyName();
        if (
            $childType is Relations\HasOneOrManyThrough<_, _, _, _, _, _, _> ||
            $childType is Relations\BelongsToMany<_, _, _, _, _, _, _>
        )
            $field = $related->getTable().'.'.$field;
        $query = $childType->getQuery()->clone();
        if (!($value is int || $value is float || $value is string))
            return $query->whereRaw(\Hacklar\Sql::raw('1 = 0'));
        return $query->whereRaw(
            \Hacklar\Sql::compare($field, \Hacklar\Comparison::EQ, $value),
        );
    }

    // Laravel's resolveSoftDeletableRouteBinding: route binding that also
    // matches soft-deleted models.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveSoftDeletableRouteBinding(
        mixed $value,
        ?string $field = null,
    ): Awaitable<?TModel> {
        return $this
            ->resolveRouteBindingQuery(
                $this->newQuery()->withoutGlobalScope(nameof SoftDeletingScope),
                $value,
                $field,
            )
            ->first();
    }

    public function getQueueableId(): mixed {
        return $this->getKey();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getQueueableConnection(): ?string {
        return $this->getConnectionName();
    }

    // Laravel's isPrunable and isMassPrunable: whether the class uses the
    // Prunable or MassPrunable trait.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function isPrunable(): bool {
        return self::usesTrait(nameof Prunable) || $this->isMassPrunable();
    }

    protected function isMassPrunable(): bool {
        return self::usesTrait(nameof MassPrunable);
    }

    private static function usesTrait(string $trait): bool {
        $reflection = new \ReflectionClass(static::class);
        while ($reflection is \ReflectionClass) {
            if (C\contains($reflection->getTraitNames(), $trait)) return true;
            $reflection = $reflection->getParentClass();
        }
        return false;
    }
}
