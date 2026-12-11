namespace Illuminate\Database\Eloquent\Relations\Concerns;

use type Hacklar\RelationLabel;

/**
 * Laravel's SupportsPivotInverseRelations: chaperone() sets the declaring
 * and related models on the pivot models a belongs-to-many relation
 * builds. Laravel takes relation names and guesses them from the pivot
 * keys; here it takes the pivot model's typed relation labels, whose
 * value types must accept the parent and related models, so there is
 * nothing to guess, and an omitted label sets nothing. Related models are
 * not hydrated with their pivots here (see BelongsToMany), so the related
 * model is only set where one is given.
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

    // The pivot relations chaperone() set, as Laravel's properties hold,
    // named from a new pivot since the labels resolve on the pivot model.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPivotInverseRelationships(): (?string, ?string) {
        $declaring = $this->declaringInverseRelationship;
        $related = $this->relatedInverseRelationship;
        if ($declaring is null && $related is null) return tuple(null, null);
        $pivot = $this->newPivotInstance(dict[], false);
        return tuple(
            $declaring is null ? null : $declaring($pivot),
            $related is null ? null : $related($pivot),
        );
    }

    protected function applyChaperonesToPivot(
        TPivot $pivot,
        TParent $declaring,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?TModel $related = null,
    ): void {
        $assign = $this->declaringInverseAssignment;
        if ($assign is nonnull) $assign($pivot, $declaring);
        $assign = $this->relatedInverseAssignment;
        if ($assign is nonnull && $related is nonnull)
            $assign($pivot, $related);
    }
}
