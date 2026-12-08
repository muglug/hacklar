namespace Illuminate\Database\Eloquent;

use namespace HH\Lib\{C, Vec};
use type HackCompat\Database\EloquentModel;

/**
 * Laravel's Eloquent Collection over the ported Support\Collection.
 *
 * Differences forced by the typed port:
 * - Query builders return vec<TModel>; wrap results with the model's
 *   newCollection(), or new Collection($models).
 * - find() takes one key or model; findMany-style lookups use only().
 * - load() and loadMissing() take the models' typed relation labels and
 *   load them in one batch for the whole collection. The aggregate and
 *   morph loaders (loadCount, loadSum, loadMorph and so on) are left out:
 *   aggregates are projected by the builder's typed withCount/withSum.
 * - fresh() reloads each model by its key on its own connection.
 * - toQuery() is left out: a collection of TModel has no typed query.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] Models name their own collection subclasses with CollectedBy. */
class Collection<TModel as EloquentModel>
    extends \Illuminate\Support\Collection<int, TModel>
    implements \Illuminate\Contracts\Queue\QueueableCollection {
    public function __construct(Traversable<TModel> $items = vec[]) {
        parent::__construct(vec($items));
    }

    private function newEloquent(
        Traversable<TModel> $items,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        return new \Illuminate\Database\Eloquent\Collection($items);
    }

    // The model with the key, or the model itself when it is in the
    // collection; the default otherwise.
    public function find(mixed $key, ?TModel $default = null): ?TModel {
        if ($key is EloquentModel) $key = $key->getKey();
        foreach ($this->items as $model) {
            if (self::sameKey($model->getKey(), $key)) return $model;
        }
        return $default;
    }

    public function findOrFail(mixed $key): TModel {
        $model = $this->find($key);
        if ($model is nonnull) return $model;
        $exception = new ModelNotFoundException();
        $first = C\first($this->items);
        if ($first is nonnull) {
            $exception->setModel(\get_class($first), vec[self::keyOf($key)]);
        }
        throw $exception;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function load(
        \Hacklar\EagerLoad<TModel> ...$relations
    ): Awaitable<this> {
        await $this->loadRelations(vec($relations), false);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public async function loadMissing(
        \Hacklar\EagerLoad<TModel> ...$relations
    ): Awaitable<this> {
        await $this->loadRelations(vec($relations), true);
        return $this;
    }

    private async function loadRelations(
        vec<\Hacklar\EagerLoad<TModel>> $relations,
        bool $missing,
    ): Awaitable<void> {
        $first = C\first($this->items);
        if ($first is null) return;
        $state = new \Hacklar\EagerLoadState($missing);
        await $state->loadSelections(
            $first->getConnection(),
            vec($this->items),
            $relations,
        );
    }

    <<__Override>>
    public function contains(mixed $value): bool {
        if ($value is EloquentModel)
            return C\any($this->items, $model ==> $model->is($value));
        if ($value is arraykey)
            return C\any(
                $this->items,
                $model ==> self::sameKey($model->getKey(), $value),
            );
        return parent::contains($value);
    }

    <<__Override>>
    public function doesntContain(mixed $value): bool {
        return !$this->contains($value);
    }

    public function modelKeys(): vec<mixed> {
        return Vec\map($this->items, $model ==> $model->getKey());
    }

    // Each model reloaded from the database; missing models are dropped.
    public async function fresh(
    ): Awaitable<\Illuminate\Database\Eloquent\Collection<TModel>> {
        $fresh = vec[];
        foreach ($this->items as $model) {
            $reloaded = await $model->fresh();
            if ($reloaded is nonnull) $fresh[] = $reloaded;
        }
        return $this->newEloquent($fresh);
    }

    <<__Override>>
    public function diff(
        Traversable<TModel> $items,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        $dictionary = $this->getDictionary($items);
        return $this->newEloquent(Vec\filter(
            $this->items,
            $model ==> !C\contains_key($dictionary, self::key($model)),
        ));
    }

    <<__Override>>
    public function intersect(
        Traversable<TModel> $items,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        $dictionary = $this->getDictionary($items);
        return $this->newEloquent(Vec\filter(
            $this->items,
            $model ==> C\contains_key($dictionary, self::key($model)),
        ));
    }

    <<__Override>>
    public function unique(
        ?(function(TModel, int): mixed) $callback = null,
        bool $strict = false,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        if ($callback is nonnull)
            return $this->newEloquent(parent::unique($callback, $strict));
        return $this->newEloquent(vec($this->getDictionary()));
    }

    // The models with the given keys, as Laravel's only($keys).
    <<__Override>>
    public function only(
        Traversable<mixed> $keys,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        $wanted = keyset(Vec\map($keys, $key ==> self::keyOf($key)));
        return $this->newEloquent(Vec\filter(
            $this->items,
            $model ==> C\contains_key($wanted, self::key($model)),
        ));
    }

    <<__Override>>
    public function except(
        Traversable<mixed> $keys,
    ): \Illuminate\Database\Eloquent\Collection<TModel> {
        $skip = keyset(Vec\map($keys, $key ==> self::keyOf($key)));
        return $this->newEloquent(Vec\filter(
            $this->items,
            $model ==> !C\contains_key($skip, self::key($model)),
        ));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function makeHidden(
        Concerns\VisibilityAttributes $attributes,
    ): this {
        foreach ($this->items as $model)
            $model->makeHidden($attributes);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function mergeHidden(vec<string> $attributes): this {
        foreach ($this->items as $model)
            $model->mergeHidden($attributes);
        return $this;
    }

    public function setHidden(vec<string> $hidden): this {
        foreach ($this->items as $model)
            $model->setHidden($hidden);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function makeVisible(
        Concerns\VisibilityAttributes $attributes,
    ): this {
        foreach ($this->items as $model)
            $model->makeVisible($attributes);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function mergeVisible(vec<string> $attributes): this {
        foreach ($this->items as $model)
            $model->mergeVisible($attributes);
        return $this;
    }

    public function setVisible(vec<string> $visible): this {
        foreach ($this->items as $model)
            $model->setVisible($visible);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    public function append(Attributes\AppendSelection $attributes): this {
        $names = $attributes is string ? vec[$attributes] : $attributes;
        foreach ($this->items as $model)
            $model->mergeAppends($names);
        return $this;
    }

    public function setAppends(vec<string> $appends): this {
        foreach ($this->items as $model)
            $model->setAppends($appends);
        return $this;
    }

    public function withoutAppends(): this {
        return $this->setAppends(vec[]);
    }

    // The models keyed by their primary keys.
    public function getDictionary(
        ?Traversable<TModel> $items = null,
    ): dict<arraykey, TModel> {
        $dictionary = dict[];
        foreach ($items ?? $this->items as $model)
            $dictionary[self::key($model)] = $model;
        return $dictionary;
    }

    public function getQueueableClass(): ?string {
        $classes = keyset[];
        foreach ($this->items as $model)
            $classes[] = \get_class($model);
        if (C\count($classes) > 1)
            throw new \LogicException(
                'Queueing collections with multiple model types is not supported.',
            );
        return C\first($classes);
    }

    public function getQueueableIds(): vec<mixed> {
        return $this->modelKeys();
    }

    // The relations loaded on every model of the collection.
    public function getQueueableRelations(): vec<string> {
        $relations = null;
        foreach ($this->items as $model) {
            $loaded = $model->getQueueableRelations();
            $relations = $relations is null
                ? $loaded
                : Vec\filter($relations, $name ==> C\contains($loaded, $name));
        }
        return $relations ?? vec[];
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getQueueableConnection(): ?string {
        $connections = keyset[];
        foreach ($this->items as $model)
            $connections[] = $model->getConnectionName() ?? '';
        if (C\count($connections) > 1)
            throw new \LogicException(
                'Queueing collections with multiple model connections is not supported.',
            );
        $connection = C\first($connections);
        return $connection === '' ? null : $connection;
    }

    private static function key(EloquentModel $model): arraykey {
        return self::keyOf($model->getKey());
    }

    private static function keyOf(mixed $key): arraykey {
        if ($key is EloquentModel) $key = $key->getKey();
        if ($key is arraykey) return $key;
        return $key is float ? (string)$key : '';
    }

    private static function sameKey(mixed $left, mixed $right): bool {
        if ($left is null || $right is null) return false;
        return (string)self::keyOf($left) === (string)self::keyOf($right);
    }
}
