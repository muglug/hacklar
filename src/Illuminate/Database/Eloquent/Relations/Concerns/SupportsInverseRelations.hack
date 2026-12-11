namespace Illuminate\Database\Eloquent\Relations\Concerns;

use namespace HH\Lib\{C, Vec};
use type Hacklar\RelationLabel;
use type Illuminate\Support\Str;
use type Illuminate\Database\Eloquent\Builder;
use type Illuminate\Database\Eloquent\Relations\Relation;

/**
 * Laravel's inverse() takes an optional relation name and guesses one from
 * the parent's class when it is missing. Here it takes the related model's
 * relation label (a label of its relations enum), whose value type must
 * accept the parent, so there
 * is nothing to guess. The label sets the relation on each model the
 * relation query returns.
 */
trait SupportsInverseRelations<
    TFields,
    TModel,
    TRelations,
    TParent,
    TQuery as Builder<TFields, TModel, TRelations>,
    TResult,
> {
    require extends Relation<
        TFields,
        TModel,
        TRelations,
        TParent,
        TQuery,
        TResult,
    >;

    abstract public function getForeignKeyName(): string;

    private ?string $inverseRelationship = null;
    private ?(function(TModel, TParent): void) $inverseAssignment = null;
    private bool $inverseHooked = false;

    public function inverse<TValue super TParent>(
        \HH\EnumClass\Label<TRelations, RelationLabel<TModel, TValue>>
            $relation,
    ): this {
        $relation = $this->getQuery()->relation($relation);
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
        \HH\EnumClass\Label<TRelations, RelationLabel<TModel, TValue>>
            $relation,
    ): this {
        return $this->inverse($relation);
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Laravel API. */
    protected function applyInverseRelationToCollection(
        vec<TModel> $models,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TParent $parent = null,
    ): vec<TModel> {
        foreach ($models as $model)
            $this->applyInverseRelationToModel($model, $parent);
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

    // Laravel's guessInverseRelation: the first possible inverse name that
    // the related model declares as a relation. inverse() takes the label
    // itself, so this only reports the guess.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function guessInverseRelation(): ?string {
        $related = $this->getQuery()->getModel();
        if (!$related is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>)
            return null;
        return C\find(
            $this->getPossibleInverseRelations(),
            $relation ==> $related->isRelation($relation),
        );
    }

    // Laravel's getPossibleInverseRelations: names derived from the foreign
    // key, the parent's foreign key and class, "owner", and "parent" for a
    // self relation.
    protected function getPossibleInverseRelations(): vec<string> {
        $parent = $this->getParent();
        invariant(
            $parent is \Illuminate\Database\Eloquent\Model<_, _, _, _, _>,
            'Expected a parent Eloquent model',
        );
        $key = $parent->getKeyName();
        $class = \get_class($parent);
        $candidates = vec[
            Str::camel(Str::beforeLast($this->getForeignKeyName(), $key)),
            Str::camel(Str::beforeLast($parent->getForeignKey(), $key)),
            Str::camel(\HH\Lib\Str\split($class, '\\') |> \HH\Lib\C\lastx($$)),
            'owner',
        ];
        if (\get_class($this->getQuery()->getModel()) === $class)
            $candidates[] = 'parent';
        return Vec\unique(Vec\filter($candidates, $name ==> $name !== ''));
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
