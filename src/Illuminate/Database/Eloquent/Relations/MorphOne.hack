namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;

final class MorphOne<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
    TCreate,
>
    extends MorphOneOrMany<
        TFields,
        TModel,
        TParent,
        TQuery,
        TKey,
        TCreate,
        ?TModel,
    > {
    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null) return null;
        return await $this->first();
    }
}
