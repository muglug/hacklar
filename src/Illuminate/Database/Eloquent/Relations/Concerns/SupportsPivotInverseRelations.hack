namespace Illuminate\Database\Eloquent\Relations\Concerns;

use type Hacklar\RelationLabel;

/**
 * Laravel's SupportsPivotInverseRelations: chaperone() sets the declaring
 * and related models on the pivot models a belongs-to-many relation
 * builds. Laravel takes relation names and guesses them from the pivot
 * keys; here it takes the pivot model's typed relation labels, whose
 * value types must accept the parent and related models, so there is
 * nothing to guess, and an omitted label sets nothing. Related models are
 * not hydrated with their pivots here (see BelongsToMany), so the pivots
 * the relation builds get only the declaring model.
 */
trait SupportsPivotInverseRelations<TParent, TModel, TPivot> {
    // The names of the pivot relations chaperone() set, read from a pivot.
    private ?(function(TPivot): string) $declaringInverseRelationship = null;
    private ?(function(TPivot): string) $relatedInverseRelationship = null;
    private ?(function(TPivot, TParent): void) $declaringInverseAssignment =
        null;
    private ?(function(TPivot, TModel): void) $relatedInverseAssignment = null;

    abstract protected function newPivotInstance(
        \HackCompat\RawRow $attributes,
        bool $exists,
    ): TPivot;

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function chaperone<
        TPivotRelations,
        TDeclaring super TParent,
        TRelated super TModel,
    >(
        ?\HH\EnumClass\Label<TPivotRelations, RelationLabel<TPivot, TDeclaring>>
            $declaring = null,
        ?\HH\EnumClass\Label<TPivotRelations, RelationLabel<TPivot, TRelated>>
            $related = null,
    ): this where TPivot as \HackCompat\Database\HasRelations<TPivotRelations> {
        $this->declaringInverseRelationship = $declaring is null
            ? null
            : (TPivot $pivot) ==> $pivot::relation($declaring)->name();
        $this->declaringInverseAssignment = $declaring is null
            ? null
            : (TPivot $pivot, TParent $model) ==> {
                $pivot::relation($declaring)->assign($pivot, $model);
            };
        $this->relatedInverseRelationship = $related is null
            ? null
            : (TPivot $pivot) ==> $pivot::relation($related)->name();
        $this->relatedInverseAssignment = $related is null
            ? null
            : (TPivot $pivot, TModel $model) ==> {
                $pivot::relation($related)->assign($pivot, $model);
            };
        return $this;
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function withoutChaperone(): this {
        $this->declaringInverseRelationship = null;
        $this->relatedInverseRelationship = null;
        $this->declaringInverseAssignment = null;
        $this->relatedInverseAssignment = null;
        return $this;
    }

    // Laravel sets both models on the pivot it hydrates onto each related
    // model. Related models are not hydrated with pivots here, so the
    // relation's own pivots get only the declaring model
    // (applyDeclaringChaperoneToPivot()); this sets both where a related
    // model and its pivot are at hand.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function applyChaperonesToPivot(
        TPivot $pivot,
        TParent $declaring,
        TModel $related,
    ): void {
        $this->applyDeclaringChaperoneToPivot($pivot, $declaring);
        $assign = $this->relatedInverseAssignment;
        if ($assign is nonnull) $assign($pivot, $related);
    }

    private function applyDeclaringChaperoneToPivot(
        TPivot $pivot,
        TParent $declaring,
    ): void {
        $assign = $this->declaringInverseAssignment;
        if ($assign is nonnull) $assign($pivot, $declaring);
    }
}
