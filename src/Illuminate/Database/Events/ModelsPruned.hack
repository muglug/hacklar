namespace Illuminate\Database\Events;

// model:prune deleted $count records of the model.
final class ModelsPruned {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public string $model,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public int $count,
    ) {}
}
