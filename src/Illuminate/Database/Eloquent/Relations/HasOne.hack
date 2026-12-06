namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;

final class HasOne<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
> extends HasOneOrMany<TFields, TModel, TParent, TQuery, TKey, ?TModel> {
    use Concerns\CanBeOneOfMany<TFields, TModel, TParent, TQuery, TKey>;

    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null) return null;
        return await $this->first();
    }
}
