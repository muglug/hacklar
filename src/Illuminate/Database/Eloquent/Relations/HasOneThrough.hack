namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\{Builder, Model};

/**
 * Laravel's is() runs a synchronous existence query; queries are async
 * here, so is() and isNot() return awaitables. The one-of-many helpers are
 * not ported for through relations: CanBeOneOfMany ranks rows by the
 * related foreign key, which a through relation does not have.
 */
final class HasOneThrough<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as arraykey,
> extends HasOneOrManyThrough<TFields, TModel, TParent, TQuery, TKey, ?TModel> {
    use Concerns\SupportsDefaultModels<TModel, TParent>;

    public function initRelation(
        vec<TParent> $models,
        string $relation,
    ): vec<TParent> {
        foreach ($models as $model)
            self::setRelationOn(
                $model,
                $relation,
                $this->getDefaultFor($model),
            );
        return $models;
    }

    public function match(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent> {
        return $this->matchThrough($models, $results, $relation, true);
    }

    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null)
            return $this->getDefaultFor($this->parent);
        return await $this->first() ?? $this->getDefaultFor($this->parent);
    }

    protected function newRelatedInstanceFor(TParent $_parent): TModel {
        return $this->query->newModelInstance();
    }

    public async function is(?TModel $model): Awaitable<bool> {
        if ($model is null || $this->getParentKey() is null) return false;
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _> && $model is Model<_, _, _, _>,
            'Expected related Eloquent models',
        );
        if (
            $related->getTable() !== $model->getTable() ||
            $related->getConnectionName() !== $model->getConnectionName()
        )
            return false;
        $key = $model->getKey();
        if (!($key is arraykey)) return false;
        return await $this->query->clone()->whereKey($key)->exists();
    }

    public async function isNot(?TModel $model): Awaitable<bool> {
        return !(await $this->is($model));
    }
}
