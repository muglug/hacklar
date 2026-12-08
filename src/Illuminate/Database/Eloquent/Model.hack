namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Database\Eloquent\Attributes\Scope as LocalScope;

<<__ConsistentConstruct>>
abstract class Model<TFields, TInsert, TUpdate, TModel>
    implements
        Arrayable<string, mixed>,
        \JsonSerializable,
        \Illuminate\Contracts\Broadcasting\HasBroadcastChannel,
        \Illuminate\Contracts\Routing\UrlRoutable,
        \HackCompat\Database\EloquentModel {
    use \Illuminate\Database\Eloquent\Concerns\GuardsAttributes;
    use \Illuminate\Database\Eloquent\Concerns\HasAttributes<TFields>;
    use \Illuminate\Database\Eloquent\Concerns\HasEvents<TModel>;
    use \Illuminate\Database\Eloquent\Concerns\HasGlobalScopes<TFields, TModel>;
    use \Illuminate\Database\Eloquent\Concerns\HasRelationships<TModel>;
    use \Illuminate\Database\Eloquent\Concerns\HasTimestamps;
    use \Illuminate\Database\Eloquent\Concerns\HidesAttributes;
    use \Illuminate\Database\Eloquent\Concerns\HasUniqueIds;
    use \Illuminate\Database\Eloquent\Concerns\PreventsCircularRecursion;
    use \Illuminate\Database\Eloquent\Concerns\TransformsToResource;
    use \HackCompat\Database\ForwardsModelQueries<TFields, TModel>;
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
        $this->initializeHasTimestamps();
        $this->initializeHidesAttributes();
        $this->initializeHasAttributes();
        $this->initializeModelAttributes();
        $this->applyDefaultAttributes();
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
            /* HAKANA_IGNORE[InvalidArgument] A reified ClassAttribute class is a class attribute class. */
            $found = $reflection->getAttributeClass($attributeClass);
            foreach ($reflection->getTraits() as $trait) {
                /* HAKANA_IGNORE[InvalidArgument] A reified ClassAttribute class is a class attribute class. */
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

    // A model using HasDefaultAttributes starts with its defaults().
    private function applyDefaultAttributes(): void {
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

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getRefreshes(): vec<string> {
        return $this->refreshes;
    }

    public function fill(TUpdate $_attributes): this {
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
        class<Builder<TFields, TModel>> $query,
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

    public async function fresh(): Awaitable<?this> {
        if (!$this->exists) return null;
        throw new \LogicException('Model does not have a primary key');
    }

    public function hasNamedScope(string $scope): bool {
        return \method_exists($this, 'scope'.Str\capitalize($scope)) ||
            static::isScopeMethodWithAttribute($scope);
    }

    protected static function isScopeMethodWithAttribute(string $name): bool {
        $class = new \ReflectionClass(static::class);
        if (!$class->hasMethod($name)) return false;
        $method = $class->getMethod($name);
        return !$method->isPrivate() &&
            $method->getAttributeClass(LocalScope::class) is nonnull;
    }

    public function registerGlobalScopes<TBuilder as Builder<TFields, TModel>>(
        TBuilder $builder,
    ): TBuilder {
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
    protected static function forwardedQuery(): Builder<TFields, TModel> {
        return (new static(static::resolveConnection(static::connectionFor())))
            ->newQuery();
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
    abstract public function newQuery(): Builder<TFields, TModel>;
    abstract public function newModelQuery(): Builder<TFields, TModel>;
    abstract public function newQueryWithoutScopes(): Builder<TFields, TModel>;
    abstract public function newQueryWithoutScope(
        GlobalScopeKey<TFields, TModel> $scope,
    ): Builder<TFields, TModel>;
    abstract public function newQueryWithoutRelationships(
    ): Builder<TFields, TModel>;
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
    public function getKeyForSaveQuery(): mixed {
        $original = $this->getRawOriginal()[$this->getKeyName()] ?? null;
        $key = $this->getKey();
        // Prefer the typed key while it still matches the driver's raw value.
        if ($original is null || (string)$original === (string)$key)
            return $key;
        return $original;
    }

    public function getKeyForSelectQuery(): mixed {
        return $this->getKeyForSaveQuery();
    }

    // The SoftDeletes trait overrides this.
    public function isSoftDeletable(): bool {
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
        return $model is Model<_, _, _, _> &&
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
        if ($value is Model<_, _, _, _>)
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
        await $this->performInsert();
        $this->exists = true;
        $this->wasRecentlyCreated = true;
        await $this->dispatchModelEvent('created', false);
        await $this->dispatchModelEvent('saved', false);
        await $this->touchOwners();
        $this->syncOriginal();
        return true;
    }

    public function getDates(): vec<string> {
        if (!$this->usesTimestamps()) return vec[];
        $dates = vec[];
        $created = $this->getCreatedAtColumn();
        $updated = $this->getUpdatedAtColumn();
        if ($created is nonnull) $dates[] = $created;
        if ($updated is nonnull) $dates[] = $updated;
        return $dates;
    }

    public function isDateAttribute(string $key): bool {
        return \HH\Lib\C\contains($this->getDates(), $key) ||
            $this->isDateCastable($key);
    }

    public function increment<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
    ): Awaitable<int> {
        return $this->incrementOrDecrement($column, $amount);
    }

    public function decrement<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
    ): Awaitable<int> {
        return $this->incrementOrDecrement($column, -$amount);
    }

    public function incrementQuietly<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
    ): Awaitable<int> {
        return static::withoutEvents(() ==> $this->increment($column, $amount));
    }

    public function decrementQuietly<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $column,
        num $amount = 1,
    ): Awaitable<int> {
        return static::withoutEvents(() ==> $this->decrement($column, $amount));
    }

    // Updates the stored row's column, then this instance's value, as
    // Laravel does; only a stored model can be incremented here, because
    // Laravel's unsaved case updates every row in the table.
    protected async function incrementOrDecrement<T as ?num>(
        \HH\EnumClass\Label<TFields, \Hacklar\Column<T>> $key,
        num $delta,
    ): Awaitable<int> {
        invariant($this->exists, 'Only a stored model can be incremented');
        if (!await $this->dispatchModelEvent('updating')) return 0;
        $affected = await $this->newQueryWithoutScopes()
            ->whereRaw($this->setKeysForSaveQuery())
            ->increment($key, $delta);
        $name = $this->column($key)->name();
        $current = $this->getAttributes()[$name] ?? null;
        $next = $current is num ? $current + $delta : $delta;
        $this->setRawAttribute($name, $next is int ? $next : (float)$next);
        $this->syncOriginalAttribute($name);
        await $this->dispatchModelEvent('updated', false);
        return $affected;
    }

    // Adjusts several numeric columns in one UPDATE, as Laravel's
    // incrementEach does, then the raw attributes.
    public function incrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
    ): Awaitable<int> {
        return $this->incrementOrDecrementEach($columns, 1);
    }

    public function decrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
    ): Awaitable<int> {
        return $this->incrementOrDecrementEach($columns, -1);
    }

    public function incrementEachQuietly(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
    ): Awaitable<int> {
        return static::withoutEvents(() ==> $this->incrementEach($columns));
    }

    public function decrementEachQuietly(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
    ): Awaitable<int> {
        return static::withoutEvents(() ==> $this->decrementEach($columns));
    }

    protected async function incrementOrDecrementEach(
        vec<(\HH\MemberOf<TFields, \Hacklar\NamedColumn>, num)> $columns,
        int $sign,
    ): Awaitable<int> {
        invariant($this->exists, 'Only a stored model can be incremented');
        if (!await $this->dispatchModelEvent('updating')) return 0;
        $query = $this->newQueryWithoutScopes()
            ->whereRaw($this->setKeysForSaveQuery());
        if ($sign > 0) {
            $affected = await $query->incrementEach($columns);
        } else {
            $affected = await $query->decrementEach($columns);
        }
        foreach ($columns as list($column, $amount)) {
            $name = $column->name();
            $current = $this->getAttributes()[$name] ?? null;
            // Drivers may return stored numbers as strings.
            if ($current is string && \is_numeric($current))
                $current = \HH\Lib\Str\contains($current, '.') ||
                    \HH\Lib\Str\contains(\HH\Lib\Str\lowercase($current), 'e')
                    ? (float)$current
                    : (int)$current;
            $next = ($current is num ? $current : 0) + $sign * $amount;
            $this->setRawAttribute($name, $next is int ? $next : (float)$next);
            $this->syncOriginalAttribute($name);
        }
        await $this->dispatchModelEvent('updated', false);
        return $affected;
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
                    foreach (
                        await $relation->relatedModelsFor(
                            $this->modelForRelations(),
                        ) as $related
                    ) {
                        if (!$related is Model<_, _, _, _>) continue;
                        if (!$related->usesTimestamps()) continue;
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

    public async function refresh(): Awaitable<this> {
        if (!$this->exists) return $this;
        $fresh = await $this->fresh();
        if ($fresh is null)
            throw new \OutOfBoundsException('Model record does not exist');
        $this->setRawAttributes($fresh->getAttributes(), true);
        await $this->reloadRelations();
        return $this;
    }
}
