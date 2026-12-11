namespace Illuminate\Database\Eloquent\Factories;

use namespace HH\Lib\{C, Dict, Math, PseudoRandom, Vec};
use type HackCompat\Database\EloquentModel;
use type Hacklar\AggregateRelationLabel;
use type Illuminate\Database\Eloquent\Collection;

// Recycled models grouped by class name.
type Recycled = dict<string, vec<EloquentModel>>;
type FactoryStateCallback = (function(
    dict<string, mixed>,
    ?EloquentModel,
): dict<string, mixed>);
case type FactoryState = dict<string, mixed> | Sequence;

/**
 * Laravel's model Factory, typed over the model.
 *
 * Differences forced by the typed port:
 * - definition() returns the attributes; Faker is not available, so
 *   definitions supply their own values (Str::random, a counter, ...).
 *   Attribute values may be scalars, a model (its key is used) or another
 *   factory (a model is created, or recycled, and its key used; one left
 *   unexpanded by withoutParents() is omitted, where Laravel sets null);
 *   Laravel's
 *   per-attribute closures are left out, use stateUsing() to derive values.
 * - modelName() is abstract and returns the model class; Laravel guesses
 *   it from the factory name or reads UseModel.
 * - state() takes attributes or a Sequence; callback states use
 *   stateUsing(), since a case type cannot include a function.
 * - make() and create() always return an Eloquent Collection, one model
 *   when no count is set; makeOne() and createOne() return the model.
 *   Persisting is async, so the make and create methods are awaited.
 * - has(), for() and hasAttached() take the typed relation labels the
 *   models generate instead of relationship names; Laravel's magic
 *   hasPosts()/forUser() methods are left out.
 * - Models are built on the resolver's connection for connection(),
 *   through Model::setConnectionResolver(), where Laravel uses the default
 *   database connection. on() builds them on an explicit executor such as
 *   a transaction, since transactions here are values rather than state
 *   on the named connection. Models are filled unguarded through
 *   newInstance(), and the guessing helpers (guessModelNamesUsing,
 *   useNamespace, resolveFactoryName, factoryForModel) are left out.
 */
<<__ConsistentConstruct>>
abstract class Factory<TModel as EloquentModel> {

    protected ?int $count = null;
    protected vec<FactoryStateCallback> $states = vec[];
    protected vec<(function(TModel): Awaitable<void>)> $has = vec[];
    protected vec<(function(TModel): Awaitable<dict<string, mixed>>)> $for =
        vec[];
    protected vec<(function(TModel): mixed)> $afterMaking = vec[];
    protected vec<(function(TModel, ?EloquentModel): mixed)> $afterCreating =
        vec[];
    protected ?string $connection = null;
    protected ?\Hacklar\Executor $executor = null;
    protected Recycled $recycle = dict[];
    protected bool $expandRelationships = true;
    protected vec<string> $excludeRelationships = vec[];
    protected static bool $expandRelationshipsByDefault = true;

    public function __construct() {
        $this->expandRelationships = self::$expandRelationshipsByDefault;
    }

    abstract public function definition(): dict<string, mixed>;

    abstract public function modelName(): class<TModel>;

    <<__NeedsConcrete>>
    public static function new(dict<string, mixed> $attributes = dict[]): this {
        return (new static())->state($attributes)->configure();
    }

    <<__NeedsConcrete>>
    public static function times(int $count): this {
        return static::new()->count($count);
    }

    public function configure(): this {
        return $this;
    }

    // The expanded attributes for one model.
    public async function raw(
        dict<string, mixed> $attributes = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?EloquentModel $parent = null,
    ): Awaitable<dict<string, mixed>> {
        return await $this->state($attributes)->getExpandedAttributes($parent);
    }

    public async function createOne(
        dict<string, mixed> $attributes = dict[],
    ): Awaitable<TModel> {
        $models = await $this->count(null)->create($attributes);
        return C\firstx($models->all());
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function createOneQuietly(
        dict<string, mixed> $attributes = dict[],
    ): Awaitable<TModel> {
        return $this->withoutEvents(() ==> $this->createOne($attributes));
    }

    public async function createMany(
        ?vec<dict<string, mixed>> $records = null,
    ): Awaitable<Collection<TModel>> {
        $models = vec[];
        if ($records is null) {
            return await $this->create();
        }
        foreach ($records as $record)
            $models[] = await $this->count(null)->createOne($record);
        return new Collection($models);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function createManyQuietly(
        ?vec<dict<string, mixed>> $records = null,
    ): Awaitable<Collection<TModel>> {
        return $this->withoutEvents(() ==> $this->createMany($records));
    }

    public async function create(
        dict<string, mixed> $attributes = dict[],
        ?EloquentModel $parent = null,
    ): Awaitable<Collection<TModel>> {
        if (!C\is_empty($attributes))
            return await $this->state($attributes)->create(dict[], $parent);
        $results = await $this->make(dict[], $parent);
        await $this->store($results);
        await $this->callAfterCreating($results, $parent);
        return $results;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function createQuietly(
        dict<string, mixed> $attributes = dict[],
        ?EloquentModel $parent = null,
    ): Awaitable<Collection<TModel>> {
        return $this->withoutEvents(() ==> $this->create($attributes, $parent));
    }

    public function lazy(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $attributes = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?EloquentModel $parent = null,
    ): (function(): Awaitable<Collection<TModel>>) {
        return () ==> $this->create($attributes, $parent);
    }

    protected async function store(
        Collection<TModel> $results,
    ): Awaitable<void> {
        foreach ($results as $model) {
            await $model->save();
            await $this->createChildren($model);
        }
    }

    protected async function createChildren(TModel $model): Awaitable<void> {
        foreach ($this->has as $has)
            await $has($model);
    }

    public async function makeOne(
        dict<string, mixed> $attributes = dict[],
    ): Awaitable<TModel> {
        $models = await $this->count(null)->make($attributes);
        return C\firstx($models->all());
    }

    // Laravel's insert(): makes the models and inserts their rows in one
    // statement, without model events. Unique ids and timestamps are filled
    // as the builder's fillAndInsert() fills them.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function insert(
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $attributes = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?EloquentModel $parent = null,
    ): Awaitable<void> {
        $models = (await $this->make($attributes, $parent))->all();
        if (C\is_empty($models)) return;
        $rows = vec[];
        foreach ($models as $model) {
            if ($model is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>) {
                $model->setUniqueIds();
                if ($model->usesTimestamps()) $model->updateTimestamps();
            }
            $rows[] = $model->getAttributes();
        }
        $first = C\firstx($models);
        invariant(
            $first is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>,
            'Expected an Eloquent model',
        );
        $query = $first->newQueryWithoutScopes();
        await $query->getConnection()->execute(
            $query->getGrammar()->compileInsert($first->getTable(), $rows),
        );
    }

    public async function make(
        dict<string, mixed> $attributes = dict[],
        ?EloquentModel $parent = null,
    ): Awaitable<Collection<TModel>> {
        if (!C\is_empty($attributes))
            return await $this->state($attributes)->make(dict[], $parent);
        $count = $this->count ?? 1;
        $instances = vec[];
        for ($i = 0; $i < $count; $i++)
            $instances[] = await $this->makeInstance($parent);
        $collection = new Collection($instances);
        await $this->callAfterMaking($collection);
        return $collection;
    }

    public async function makeMany(
        ?vec<dict<string, mixed>> $records = null,
    ): Awaitable<Collection<TModel>> {
        if ($records is null) return await $this->make();
        $models = vec[];
        foreach ($records as $record)
            $models[] = await $this->count(null)->makeOne($record);
        return new Collection($models);
    }

    protected async function makeInstance(
        ?EloquentModel $parent,
    ): Awaitable<TModel> {
        $attributes = await $this->getExpandedAttributes($parent);
        return $this->newModel($attributes);
    }

    protected async function getExpandedAttributes(
        ?EloquentModel $parent,
    ): Awaitable<dict<string, mixed>> {
        return await $this->expandAttributes(
            await $this->getRawAttributes($parent),
        );
    }

    protected async function getRawAttributes(
        ?EloquentModel $parent,
    ): Awaitable<dict<string, mixed>> {
        $attributes = $this->definition();
        if (!C\is_empty($this->for))
            $attributes =
                Dict\merge($attributes, await $this->parentResolvers());
        foreach ($this->states as $state)
            $attributes = Dict\merge($attributes, $state($attributes, $parent));
        return $attributes;
    }

    protected async function parentResolvers(): Awaitable<dict<string, mixed>> {
        $prototype = $this->newModel();
        $attributes = dict[];
        foreach ($this->for as $for)
            $attributes = Dict\merge($attributes, await $for($prototype));
        return $attributes;
    }

    // Factories in the attributes become the keys of created (or recycled)
    // models and models become their keys.
    protected async function expandAttributes(
        dict<string, mixed> $definition,
    ): Awaitable<dict<string, mixed>> {
        $expanded = dict[];
        foreach ($definition as $key => $attribute) {
            if ($attribute is Factory<_>) {
                if (
                    !$this->expandRelationships ||
                    C\contains($this->excludeRelationships, $key) ||
                    C\contains(
                        $this->excludeRelationships,
                        \HH\class_to_classname($attribute->modelName()),
                    )
                ) {
                    // Left unset where Laravel sets null: the typed
                    // attributes of a non-null key column reject null.
                    continue;
                } else {
                    $recycled =
                        $this->getRandomRecycledModel($attribute->modelName());
                    $model = $recycled;
                    if ($model is null)
                        $model = await $attribute->recycle($this->recycle)
                            ->onExecutor($this->executor)
                            ->createOne();
                    $attribute =
                        $model->getAttributeByName($model->getKeyName());
                }
            } else if ($attribute is EloquentModel) {
                $attribute =
                    $attribute->getAttributeByName($attribute->getKeyName());
            }
            $expanded[$key] = $attribute;
        }
        return $expanded;
    }

    // Laravel's Conditionable returns the callback's result; factories are
    // immutable, so these do, where the shared Conditionable trait returns
    // the instance it changed in place.
    public function when(
        mixed $value,
        (function(this, mixed): this) $callback,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(this, mixed): this) $default = null,
    ): this {
        if (self::truthy($value)) return $callback($this, $value);
        return $default is null ? $this : $default($this, $value);
    }

    public function unless(
        mixed $value,
        (function(this, mixed): this) $callback,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?(function(this, mixed): this) $default = null,
    ): this {
        if (!self::truthy($value)) return $callback($this, $value);
        return $default is null ? $this : $default($this, $value);
    }

    private static function truthy(mixed $value): bool {
        if ($value is null || $value === false) return false;
        if ($value is int) return $value !== 0;
        if ($value is float) return $value !== 0.0;
        if ($value is string) return $value !== '' && $value !== '0';
        if ($value is Container<_>) return !C\is_empty($value);
        return true;
    }

    public function state(FactoryState $state): this {
        if ($state is Sequence)
            return $this->stateUsing(
                ($attributes, $parent) ==> $state->next($attributes, $parent),
            );
        return $this->stateUsing(($_, $_) ==> $state);
    }

    private function stateUsing(FactoryStateCallback $state): this {
        $factory = clone $this;
        $factory->states[] = $state;
        return $factory;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function prependState(FactoryState $state): this {
        $factory = $this->state($state);
        $last = C\lastx($factory->states);
        $factory->states = Vec\concat(
            vec[$last],
            Vec\take($factory->states, C\count($factory->states) - 1),
        );
        return $factory;
    }

    public function set(string $key, mixed $value): this {
        return $this->state(dict[$key => $value]);
    }

    public function sequence(dict<string, mixed> ...$sequence): this {
        return $this->state(new Sequence(...$sequence));
    }

    public function forEachSequence(dict<string, mixed> ...$sequence): this {
        return
            $this->state(new Sequence(...$sequence))->count(C\count($sequence));
    }

    public function crossJoinSequence(
        vec<dict<string, mixed>> ...$sequence
    ): this {
        return $this->state(new CrossJoinSequence(...$sequence));
    }

    // Creates related models through the parent's has-one, has-many or
    // belongs-to-many label after each model is created.
    public function has<
        TRelatedFields,
        TRelated as EloquentModel,
        TRelatedRelations,
        TResult,
        TRelations,
    >(
        Factory<TRelated> $factory,
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relationship,
    ): this where TModel as \HackCompat\Database\HasRelations<TRelations> {
        $relation = new Relationship(
            $factory,
            (TModel $owner) ==> $owner::relation($relationship),
        );
        $copy = clone $this;
        $copy->has[] = $model ==> $relation
            ->recycle($copy->recycle, $copy->executor)
            ->createFor($model);
        return $copy;
    }

    // Attaches related models, made by the factory or given, through the
    // parent's belongs-to-many label with the pivot attributes.
    public function hasAttached<
        TRelatedFields,
        TRelated as EloquentModel,
        TRelatedRelations,
        TResult,
        TRelations,
    >(
        Factory<TRelated> $factory,
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relationship,
        dict<string, mixed> $pivot = dict[],
    ): this where TModel as \HackCompat\Database\HasRelations<TRelations> {
        return $this->hasAttachedUsing($factory, $relationship, $_ ==> $pivot);
    }

    public function hasAttachedUsing<
        TRelatedFields,
        TRelated as EloquentModel,
        TRelatedRelations,
        TResult,
        TRelations,
    >(
        Factory<TRelated> $factory,
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TRelated,
            TRelatedRelations,
            TResult,
        >> $relationship,
        (function(TModel): dict<string, mixed>) $pivot,
        vec<TRelated> $models = vec[],
    ): this where TModel as \HackCompat\Database\HasRelations<TRelations> {
        $relation = new BelongsToManyRelationship(
            $factory,
            $pivot,
            (TModel $owner) ==> $owner::relation($relationship),
            $models,
        );
        $copy = clone $this;
        $copy->has[] = $model ==> $relation
            ->recycle($copy->recycle, $copy->executor)
            ->createFor($model);
        return $copy;
    }

    // Sets the foreign key of the model's belongs-to label from a parent
    // created by the factory, or the given parent.
    public function for<
        TRelatedFields,
        TParent as EloquentModel,
        TParentRelations,
        TResult,
        TRelations,
    >(
        Factory<TParent> $factory,
        \HH\EnumClass\Label<TRelations, AggregateRelationLabel<
            TModel,
            TRelatedFields,
            TParent,
            TParentRelations,
            TResult,
        >> $relationship,
        ?TParent $model = null,
    ): this where TModel as \HackCompat\Database\HasRelations<TRelations> {
        $relation = new BelongsToRelationship(
            $factory,
            (TModel $owner) ==> $owner::relation($relationship),
            $model,
        );
        $copy = clone $this;
        $copy->for[] = $prototype ==> $relation
            ->recycle($copy->recycle, $copy->executor)
            ->attributesFor($prototype);
        return $copy;
    }

    // Models to reuse for relationships instead of creating new ones.
    public function recycle(mixed $model): this {
        $copy = clone $this;
        $models = vec[];
        if ($model is EloquentModel) {
            $models[] = $model;
        } else if ($model is Traversable<_>) {
            foreach ($model as $item) {
                if ($item is EloquentModel) $models[] = $item;
                else if ($item is Traversable<_>)
                    foreach ($item as $nested)
                        if ($nested is EloquentModel) $models[] = $nested;
            }
        }
        foreach ($models as $item) {
            $class = \get_class($item);
            $copy->recycle[$class] ??= vec[];
            $copy->recycle[$class][] = $item;
        }
        return $copy;
    }

    public function getRandomRecycledModel(
        class<EloquentModel> $modelClassName,
    ): ?EloquentModel {
        $models =
            $this->recycle[\HH\class_to_classname($modelClassName)] ?? vec[];
        if (C\is_empty($models)) return null;
        $model = $models[PseudoRandom\int(0, C\count($models) - 1)];
        return $model;
    }

    public function afterMaking((function(TModel): mixed) $callback): this {
        $copy = clone $this;
        $copy->afterMaking[] = $callback;
        return $copy;
    }

    public function afterCreating(
        (function(TModel, ?EloquentModel): mixed) $callback,
    ): this {
        $copy = clone $this;
        $copy->afterCreating[] = $callback;
        return $copy;
    }

    public function withoutAfterMaking(): this {
        $copy = clone $this;
        $copy->afterMaking = vec[];
        return $copy;
    }

    public function withoutAfterCreating(): this {
        $copy = clone $this;
        $copy->afterCreating = vec[];
        return $copy;
    }

    protected async function callAfterMaking(
        Collection<TModel> $instances,
    ): Awaitable<void> {
        foreach ($instances as $model)
            foreach ($this->afterMaking as $callback) {
                $result = $callback($model);
                if ($result is Awaitable<_>) await $result;
            }
    }

    protected async function callAfterCreating(
        Collection<TModel> $instances,
        ?EloquentModel $parent = null,
    ): Awaitable<void> {
        foreach ($instances as $model)
            foreach ($this->afterCreating as $callback) {
                $result = $callback($model, $parent);
                if ($result is Awaitable<_>) await $result;
            }
    }

    public function count(?int $count): this {
        $copy = clone $this;
        $copy->count = $count;
        return $copy;
    }

    // Leaves factory attributes unexpanded (null), or only those for the
    // given attribute or model class names.
    public function withoutParents(vec<string> $parents = vec[]): this {
        $copy = clone $this;
        if (C\is_empty($parents)) {
            $copy->expandRelationships = false;
        } else {
            $copy->excludeRelationships = $parents;
        }
        return $copy;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getConnectionName(): ?string {
        return $this->connection;
    }

    public function connection(?string $connection): this {
        $copy = clone $this;
        $copy->connection = $connection;
        return $copy;
    }

    // Builds the models on the given executor (a transaction, say) instead
    // of a resolved connection.
    public function on(\Hacklar\Executor $executor): this {
        $copy = clone $this;
        $copy->executor = $executor;
        return $copy;
    }

    // on() when an executor is given, for nested factories.
    public function onExecutor(?\Hacklar\Executor $executor): this {
        return $executor is null ? $this : $this->on($executor);
    }

    // A new model with the attributes, filled unguarded.
    public function newModel(dict<string, mixed> $attributes = dict[]): TModel {
        $class = $this->modelName();
        $db = $this->executor ??
            \Illuminate\Database\Eloquent\Model::resolveConnection(
                $this->connection,
            );
        $model = $class::newModelOn($db);
        return $class::unguarded(() ==> $model->newInstance($attributes));
    }

    private function withoutEvents<T>(
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $class = $this->modelName();
        return $class::withoutEvents($callback);
    }

    public static function expandRelationshipsByDefault(): void {
        self::$expandRelationshipsByDefault = true;
    }

    public static function dontExpandRelationshipsByDefault(): void {
        self::$expandRelationshipsByDefault = false;
    }

    public static function flushState(): void {
        self::$expandRelationshipsByDefault = true;
    }
}
