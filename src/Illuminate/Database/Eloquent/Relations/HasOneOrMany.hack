namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;
use type Hacklar\{Column, Comparison, Sql};

abstract class HasOneOrMany<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as ?arraykey,
    TResult,
> extends Relation<TFields, TModel, TParent, TQuery, TResult> {
    public function __construct(
        TQuery $query,
        TParent $parent,
        protected Column<TKey> $foreignKey,
        private string $localKey,
        private (function(): ?TKey) $parentKey,
        bool $constrain = true,
    ) {
        parent::__construct($query, $parent);
        if ($constrain) $this->addConstraints();
    }

    public function addConstraints(): void {
        $foreign = $this->getForeignKeyName();
        $this->query
            ->whereRaw(
                Sql::compare($foreign, Comparison::EQ, $this->getParentKey()),
            )
            ->whereRaw(Sql::compare($foreign, Comparison::NE, null));
    }

    protected function oneOfManyCandidateConstraint(): ?Sql {
        return null;
    }

    public function getParentKey(): ?TKey {
        return ($this->parentKey)();
    }

    public function getForeignKeyName(): string {
        return $this->foreignKey->name();
    }

    public function getLocalKeyName(): string {
        return $this->localKey;
    }
}
