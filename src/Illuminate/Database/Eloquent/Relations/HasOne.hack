namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;

final class HasOne<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
    TCreate,
>
    extends
        HasOneOrMany<TFields, TModel, TParent, TQuery, TKey, TCreate, ?TModel> {
    use Concerns\CanBeOneOfMany<
        TFields,
        TModel,
        TParent,
        TQuery,
        TKey,
        TCreate,
    >;

    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null) return null;
        return await $this->first();
    }
}
