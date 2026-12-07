namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;

final class HasMany<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
    TCreate,
>
    extends HasOneOrMany<
        TFields,
        TModel,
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

    public function one(
    ): HasOne<TFields, TModel, TParent, TQuery, TKey, TCreate> {
        return new HasOne<TFields, TModel, TParent, TQuery, TKey, TCreate>(
            $this->query,
            $this->parent,
            $this->foreignKey,
            $this->getLocalKeyName(),
            () ==> $this->getParentKey(),
            $this->newRelated,
            $this->associate,
            $this->persist,
            false,
        );
    }
}
