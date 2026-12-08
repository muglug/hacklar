namespace Illuminate\Database\Eloquent\Relations\Concerns;

/**
 * Laravel's withDefault() takes true, false, an attribute array or a
 * closure. Attributes are typed per model, so here it takes an optional
 * callback that receives the new related model and the parent; with no
 * callback the default is the empty related model. withoutDefault()
 * stands in for withDefault(false).
 */
trait SupportsDefaultModels<TModel, TParent> {
    private bool $withDefault = false;
    private ?(function(TModel, TParent): mixed) $defaultCallback = null;

    // A new related model for the parent, as the default result.
    abstract protected function newRelatedInstanceFor(TParent $parent): TModel;

    public function withDefault(
        ?(function(TModel, TParent): mixed) $callback = null,
    ): this {
        $this->withDefault = true;
        $this->defaultCallback = $callback;
        return $this;
    }

    public function withoutDefault(): this {
        $this->withDefault = false;
        $this->defaultCallback = null;
        return $this;
    }

    protected function getDefaultFor(TParent $parent): ?TModel {
        if (!$this->withDefault) return null;
        $instance = $this->newRelatedInstanceFor($parent);
        $callback = $this->defaultCallback;
        if ($callback is nonnull) $callback($instance, $parent);
        return $instance;
    }
}
