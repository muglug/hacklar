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
    private ?string $declaringInverseRelationship = null;
    private ?string $relatedInverseRelationship = null;
    private ?(function(TPivot, TParent): void) $declaringInverseAssignment =
        null;
    private ?(function(TPivot, TModel): void) $relatedInverseAssignment = null;

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function chaperone<TDeclaring super TParent, TRelated super TModel>(
        ?RelationLabel<TPivot, TDeclaring> $declaring = null,
        ?RelationLabel<TPivot, TRelated> $related = null,
    ): this {
        $this->declaringInverseRelationship = $declaring?->name();
        $this->declaringInverseAssignment = $declaring is null
            ? null
            : (TPivot $pivot, TParent $model) ==> {
                $declaring->assign($pivot, $model);
            };
        $this->relatedInverseRelationship = $related?->name();
        $this->relatedInverseAssignment = $related is null
            ? null
            : (TPivot $pivot, TModel $model) ==> {
                $related->assign($pivot, $model);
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

    // The pivot relations chaperone() set, as Laravel's properties hold.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPivotInverseRelationships(): (?string, ?string) {
        return tuple(
            $this->declaringInverseRelationship,
            $this->relatedInverseRelationship,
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
