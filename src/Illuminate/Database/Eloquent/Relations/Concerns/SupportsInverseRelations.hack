namespace Illuminate\Database\Eloquent\Relations\Concerns;

use type Hacklar\RelationLabel;
use type Illuminate\Database\Eloquent\Builder;
use type Illuminate\Database\Eloquent\Relations\Relation;

/**
 * Laravel's inverse() takes an optional relation name and guesses one from
 * the parent's class when it is missing. Here it takes the related model's
 * typed relation label, whose value type must accept the parent, so there
 * is nothing to guess. The label sets the relation on each model the
 * relation query returns.
 */
trait SupportsInverseRelations<
    TFields,
    TModel,
    TParent,
    TQuery as Builder<TFields, TModel>,
    TResult,
> {
    require extends Relation<TFields, TModel, TParent, TQuery, TResult>;

    private ?string $inverseRelationship = null;
    private ?(function(TModel, TParent): void) $inverseAssignment = null;
    private bool $inverseHooked = false;

    public function inverse<TValue super TParent>(
        RelationLabel<TModel, TValue> $relation,
    ): this {
        $this->inverseRelationship = $relation->name();
        $this->inverseAssignment = (TModel $model, TParent $parent) ==> {
            $relation->assign($model, $parent);
        };
        if (!$this->inverseHooked) {
            $this->inverseHooked = true;
            $this->getQuery()->afterQuery((vec<TModel> $models) ==> {
                $this->applyInverseRelationToCollection($models);
                return $models;
            });
        }
        return $this;
    }

    public function chaperone<TValue super TParent>(
        RelationLabel<TModel, TValue> $relation,
    ): this {
        return $this->inverse($relation);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function applyInverseRelationToCollection(
        vec<TModel> $models,
    ): vec<TModel> {
        foreach ($models as $model)
            $this->applyInverseRelationToModel($model);
        return $models;
    }

    // Laravel's parent defaults to the relation's parent; eager matching
    // passes each model's own parent.
    protected function applyInverseRelationToModel(
        TModel $model,
        ?TParent $parent = null,
    ): TModel {
        $assign = $this->inverseAssignment;
        if ($assign is nonnull) $assign($model, $parent ?? $this->getParent());
        return $model;
    }

    public function getInverseRelationship(): ?string {
        return $this->inverseRelationship;
    }

    public function withoutInverse(): this {
        $this->inverseRelationship = null;
        $this->inverseAssignment = null;
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutChaperone(): this {
        return $this->withoutInverse();
    }
}
