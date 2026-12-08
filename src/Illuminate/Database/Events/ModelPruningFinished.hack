namespace Illuminate\Database\Events;

// The models model:prune is pruning, by name.
final class ModelPruningFinished {
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Laravel event payload. */
        public vec<string> $models,
    ) {}
}
