namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;

abstract class Relation<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TResult,
> {
    use \HackCompat\Database\ForwardsRelationQueries<TFields, TModel, TQuery>;
    use \Illuminate\Support\Traits\Conditionable;

    public function __construct(
        protected TQuery $query,
        protected TParent $parent,
    ) {}

    abstract public function getResults(): Awaitable<TResult>;

    public function get(): Awaitable<vec<TModel>> {
        return $this->query->get();
    }

    public function first(): Awaitable<?TModel> {
        return $this->query->first();
    }

    public function firstOrFail(): Awaitable<TModel> {
        return $this->query->firstOrFail();
    }

    public function sole(): Awaitable<TModel> {
        return $this->query->sole();
    }

    public function getQuery(): TQuery {
        return $this->query;
    }

    public function getParent(): TParent {
        return $this->parent;
    }

    public function getRelated(): TModel {
        return $this->query->getModel();
    }

    public function __clone(): void {
        $this->query = clone $this->query;
    }
}
