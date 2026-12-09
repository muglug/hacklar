namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;

final class HasManyThrough<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as ?arraykey,
>
    extends HasOneOrManyThrough<
        TFields,
        TModel,
        TRelations,
        TParent,
        TQuery,
        TKey,
        vec<TModel>,
    > {
    public function initRelation(
        vec<TParent> $models,
        string $relation,
    ): vec<TParent> {
        foreach ($models as $model)
            self::setRelationOn($model, $relation, vec[]);
        return $models;
    }

    public function match(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent> {
        return $this->matchThrough($models, $results, $relation, false);
    }

    public async function getResults(): Awaitable<vec<TModel>> {
        if ($this->getParentKey() is null) return vec[];
        return await $this->get();
    }

    // The same query narrowed to a single related model.
    public function one(
    ): HasOneThrough<TFields, TModel, TRelations, TParent, TQuery, TKey> {
        return new HasOneThrough<
            TFields,
            TModel,
            TRelations,
            TParent,
            TQuery,
            TKey,
        >(
            $this->query,
            $this->parent,
            $this->throughTable,
            $this->firstKey,
            $this->secondKey,
            $this->localKey,
            $this->secondLocalKey,
            $this->farParentKey,
            false,
        );
    }
}
