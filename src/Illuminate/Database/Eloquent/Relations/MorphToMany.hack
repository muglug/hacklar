namespace Illuminate\Database\Eloquent\Relations;

use namespace HH\Lib\Dict;
use type Illuminate\Database\Eloquent\Builder;
use type Hacklar\{Column, Comparison, Sql};

/**
 * A polymorphic many-to-many relation: the pivot rows also carry the morph
 * alias of the model on the morph side. With $inverse false the parent is
 * the morphed model (morphToMany); with $inverse true the related models
 * are (morphedByMany). The morph class is the alias that bin/models
 * configures, since Laravel's class-name default would tie stored rows to
 * Hack class names.
 */
final class MorphToMany<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    T as arraykey,
    TPivot,
>
    extends
        BelongsToMany<TFields, TModel, TRelations, TParent, TQuery, T, TPivot> {
    /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
    public function __construct(
        TQuery $query,
        TParent $parent,
        private string $morphType,
        private string $morphClass,
        string $table,
        string $foreignPivotKey,
        string $relatedPivotKey,
        string $parentKey,
        Column<T> $relatedKey,
        (function(): ?arraykey) $parentKeyValue,
        (function(\HackCompat\RawRow, bool): TPivot) $pivotFactory,
        ?string $relationName = null,
        private bool $inverse = false,
        bool $constrain = true,
    ) {
        parent::__construct(
            $query,
            $parent,
            $table,
            $foreignPivotKey,
            $relatedPivotKey,
            $parentKey,
            $relatedKey,
            $parentKeyValue,
            $pivotFactory,
            $relationName,
            $constrain,
        );
    }

    // The pivot column holding the morph alias.
    public function getMorphType(): string {
        return $this->morphType;
    }

    public function getQualifiedMorphTypeName(): string {
        return $this->table.'.'.$this->morphType;
    }

    // The morph alias stored in the pivot rows.
    public function getMorphClass(): string {
        return $this->morphClass;
    }

    // Whether the related models are the morphed side (morphedByMany).
    public function getInverse(): bool {
        return $this->inverse;
    }

    <<__Override>>
    protected function ownerScope(): Sql {
        return Sql::allOf(vec[
            parent::ownerScope(),
            Sql::compare($this->morphType, Comparison::EQ, $this->morphClass),
        ]);
    }

    <<__Override>>
    protected function basePivotRow(): dict<string, \HackCompat\Scalar> {
        return Dict\merge(
            parent::basePivotRow(),
            dict[$this->morphType => $this->morphClass],
        );
    }

    <<__Override>>
    protected function newPivotInstance(
        \HackCompat\RawRow $attributes,
        bool $exists,
    ): TPivot {
        $pivot = parent::newPivotInstance(
            Dict\merge(
                dict[$this->morphType => $this->morphClass],
                $attributes,
            ),
            $exists,
        );
        if ($pivot is MorphPivot<_, _, _, _, _>) {
            $pivot->setMorphType($this->morphType);
            $pivot->setMorphClass($this->morphClass);
        }
        return $pivot;
    }
}
