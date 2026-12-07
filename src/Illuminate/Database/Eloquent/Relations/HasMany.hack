namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;

final class HasMany<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
> extends HasOneOrMany<TFields, TModel, TParent, TQuery, TKey, vec<TModel>> {
    public async function getResults(): Awaitable<vec<TModel>> {
        if ($this->getParentKey() is null) return vec[];
        return await $this->get();
    }
}
