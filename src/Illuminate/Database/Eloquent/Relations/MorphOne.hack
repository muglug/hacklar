namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;
use type Hacklar\Sql;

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
    use Concerns\CanBeOneOfMany<
        TFields,
        TModel,
        TParent,
        TQuery,
        TKey,
        TCreate,
    >;

    <<__Override>>
    protected function oneOfManyCandidateConstraint(): Sql {
        // The rank is local to the declared type, even when foreign keys overlap.
        return $this->morphTypePredicate();
    }

    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null) return null;
        return await $this->first();
    }
}
