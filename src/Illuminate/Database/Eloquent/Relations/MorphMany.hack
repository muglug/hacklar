namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;

final class MorphMany<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TKey as ?arraykey,
    TCreate,
>
    extends MorphOneOrMany<
        TFields,
        TModel,
        TRelations,
        TParent,
        TQuery,
        TKey,
        TCreate,
        vec<TModel>,
    > {
    public async function getResults(): Awaitable<vec<TModel>> {
        if ($this->getParentKey() is null) return vec[];
        return await $this->get();
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function initRelation(
        vec<TParent> $models,
        string $relation,
    ): vec<TParent> {
        foreach ($models as $model)
            self::setRelationOn($model, $relation, vec[]);
        return $models;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function match(
        vec<TParent> $models,
        vec<TModel> $results,
        string $relation,
    ): vec<TParent> {
        return $this->matchMany($models, $results, $relation);
    }

    public function one(
    ): MorphOne<TFields, TModel, TRelations, TParent, TQuery, TKey, TCreate> {
        return new MorphOne<
            TFields,
            TModel,
            TRelations,
            TParent,
            TQuery,
            TKey,
            TCreate,
        >(
            $this->query,
            $this->parent,
            $this->foreignKey,
            $this->getLocalKeyName(),
            () ==> $this->getParentKey(),
            $this->morphType,
            $this->morphClass,
            $this->newRelated,
            $this->associate,
            $this->persist,
            false,
        );
    }
}
