namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Dict, Regex, Str, Vec};
use type Illuminate\Contracts\Support\Arrayable;
use type Illuminate\Database\Eloquent\Attributes\Scope as LocalScope;

<<__ConsistentConstruct>>
abstract class Model<TFields, TInsert, TUpdate, TModel>
    implements Arrayable<string, mixed> {
    use \Illuminate\Database\Eloquent\Concerns\GuardsAttributes;
    use \Illuminate\Database\Eloquent\Concerns\HasAttributes<TFields>;
    use \Illuminate\Database\Eloquent\Concerns\HasEvents<TModel>;
    use \Illuminate\Database\Eloquent\Concerns\HasGlobalScopes<TFields, TModel>;
    use \Illuminate\Database\Eloquent\Concerns\HasRelationships<TModel>;
    use \Illuminate\Database\Eloquent\Concerns\HasTimestamps;
    use \Illuminate\Database\Eloquent\Concerns\HidesAttributes;

    protected static bool $modelsShouldPreventSilentlyDiscardingAttributes =
        false;
    protected static ?(function(
        nonnull,
        vec<string>,
        MassAssignmentException,
    ): void) $discardedAttributeViolationCallback = null;

    public bool $wasRecentlyCreated = false;
    protected int $perPage = 15;
    const vec<string> INSTANCE_UPDATE_FIELDS = vec[];
    const vec<string> INSTANCE_PRIMARY_KEY = vec[];

    public function __construct(protected \Hacklar\Executor $connection) {
        $this->bootHasGlobalScopes();
        static::bootHasEvents();
        $this->initializeHasTimestamps();
        $this->initializeHidesAttributes();
        $this->initializeHasAttributes();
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

    public function hasNamedScope(string $name): bool {
        return \method_exists($this, 'scope'.Str\capitalize($name)) ||
            static::isScopeMethodWithAttribute($name);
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

    public function toArray(): dict<string, mixed> {
        return $this->arrayWithAncestors(keyset[]);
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
        await $this->performInsert();
        $this->exists = true;
        $this->wasRecentlyCreated = true;
        await $this->dispatchModelEvent('created', false);
        await $this->dispatchModelEvent('saved', false);
        $this->syncOriginal();
        return true;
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

    public function deleteQuietly(): Awaitable<?bool> {
        return static::withoutEvents(() ==> $this->delete());
    }

    public async function delete(): Awaitable<?bool> {
        if (!$this->exists) return null;
        if (!await $this->dispatchModelEvent('deleting')) return false;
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
