namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\{Builder, Model};
use type Hacklar\{Column, Comparison, Sql};

final class BelongsTo<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as arraykey,
> extends Relation<TFields, TModel, TParent, TQuery, ?TModel> {
    use Concerns\ComparesRelatedModels<TModel>;
    use Concerns\SupportsDefaultModels<TModel, TParent>;

    public function __construct(
        TQuery $query,
        TParent $child,
        private string $foreignKey,
        private Column<TKey> $ownerKey,
        private string $relationName,
        private (function(): ?TKey) $foreignKeyFromChild,
        private (function(?TModel): void) $setOwner,
    ) {
        parent::__construct($query, $child);
        $this->addConstraints();
    }

    public function addConstraints(): void {
        $this->query->whereRaw(
            Sql::compare(
                $this->getOwnerKeyName(),
                Comparison::EQ,
                $this->getParentKey(),
            ),
        );
    }

    public async function getResults(): Awaitable<?TModel> {
        if ($this->getParentKey() is null)
            return $this->getDefaultFor($this->parent);
        return await $this->first() ?? $this->getDefaultFor($this->parent);
    }

    protected function newRelatedInstanceFor(TParent $_parent): TModel {
        return $this->query->newModelInstance();
    }

    protected function getRelatedKeyFrom(TModel $model): mixed {
        invariant(
            $model is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $model->getAttributes()[$this->getOwnerKeyName()] ?? null;
    }

    public function getChild(): TParent {
        return $this->parent;
    }

    public function getForeignKeyName(): string {
        return $this->foreignKey;
    }

    public function getParentKey(): ?TKey {
        return ($this->foreignKeyFromChild)();
    }

    public function getOwnerKeyName(): string {
        return $this->ownerKey->name();
    }

    public function getRelationName(): string {
        return $this->relationName;
    }

    public function getQualifiedForeignKeyName(): string {
        $child = $this->parent;
        invariant(
            $child is Model<_, _, _, _>,
            'Expected a child Eloquent model',
        );
        return $child->getTable().'.'.$this->foreignKey;
    }

    public function getQualifiedOwnerKeyName(): string {
        $related = $this->getRelated();
        invariant(
            $related is Model<_, _, _, _>,
            'Expected a related Eloquent model',
        );
        return $related->getTable().'.'.$this->getOwnerKeyName();
    }

    // The generated callback sets the child's foreign key and caches the
    // relation, as Laravel's associate does with setAttribute and setRelation.
    public function associate(TModel $model): TParent {
        ($this->setOwner)($model);
        return $this->parent;
    }

    public function dissociate(): TParent {
        ($this->setOwner)(null);
        return $this->parent;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's alias returns the child like dissociate. */
    public function disassociate(): TParent {
        return $this->dissociate();
    }
}
