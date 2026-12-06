namespace Hacklar;

final class ModelLifecycleEvent {
    public function __construct(
        public string $event,
        public classname<nonnull> $modelClass,
        private nonnull $target,
    ) {}

    public function name(): string {
        return 'eloquent.'.$this->event.': '.$this->modelClass;
    }

    public function model<<<__Enforceable>> reify TModel as nonnull>(
    ): ?TModel {
        $target = $this->target;
        return $target is TModel ? $target : null;
    }
}
