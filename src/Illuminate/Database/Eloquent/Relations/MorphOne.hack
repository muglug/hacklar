namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\Sql;

final class MorphOne<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
    TCreate,
>
    extends
        MorphOneOrMany<TFields, TModel, TParent, TQuery, TKey, TCreate, ?TModel>
    implements \Illuminate\Contracts\Database\Eloquent\SupportsPartialRelations<
        TFields,
    > {
    use Concerns\CanBeOneOfMany<
        TFields,
        TModel,
        TParent,
        TQuery,
        TKey,
        TCreate,
    >;
    use Concerns\ComparesRelatedModels<TModel>;
    use Concerns\SupportsDefaultModels<TModel, TParent>;

    // A new related model pointing at the parent, as the default result.
    protected function newRelatedInstanceFor(TParent $_parent): TModel {
        $instance = $this->query->newModelInstance();
        if ($this->getParentKey() is nonnull) ($this->associate)($instance);
        return $instance;
    }

    protected function getRelatedKeyFrom(TModel $model): mixed {
        invariant(
            $model is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $model->getAttributes()[$this->getForeignKeyName()] ?? null;
    }

    <<__Override>>
    protected function oneOfManyCandidateConstraint(): Sql {
        // The rank is local to the declared type, even when foreign keys overlap.
        return $this->morphTypePredicate();
    }

    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null)
            return $this->getDefaultFor($this->parent);
        return await $this->first() ?? $this->getDefaultFor($this->parent);
    }
}
