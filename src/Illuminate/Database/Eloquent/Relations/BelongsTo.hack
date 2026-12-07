namespace Illuminate\Database\Eloquent\Relations;

use type Illuminate\Database\Eloquent\Builder;
use type Hacklar\{Column, Comparison, Sql};

final class BelongsTo<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TKey as arraykey,
> extends Relation<TFields, TModel, TParent, TQuery, ?TModel> {
    public function __construct(
        TQuery $query,
        TParent $child,
        private string $foreignKey,
        private Column<TKey> $ownerKey,
        private string $relationName,
        private (function(): ?TKey) $foreignKeyFromChild,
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
        if ($this->getParentKey() is null) return null;
        return await $this->first();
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
}
