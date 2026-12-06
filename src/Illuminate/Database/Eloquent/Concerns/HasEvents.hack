namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\Vec;

case type ModelEventResult = null | bool | Awaitable<?bool>;
type ModelEventListener<TModel> = (function(TModel): ModelEventResult);
type ModelObserver<TModel> = dict<string, ModelEventListener<TModel>>;
case type ModelObservers<TModel> = ModelObserver<TModel>
| vec<ModelObserver<TModel>>;
type ModelEventRegistry<TModel> =
    dict<string, dict<string, vec<ModelEventListener<TModel>>>>;
case type ObservableEventNames = string | vec<string>;

trait HasEvents<TModel> {
    private vec<string> $observables = vec[];

    abstract protected static function getModelEventListeners(
    ): ModelEventRegistry<TModel>;
    abstract protected static function setModelEventListeners(
        ModelEventRegistry<TModel> $listeners,
    ): void;
    abstract protected function modelForEvent(): TModel;

    <<__NeedsConcrete>>
    public static function observe(ModelObservers<TModel> $observers): void {
        foreach (
            $observers is vec<_> ? $observers : vec[$observers] as $observer
        ) {
            foreach ($observer as $event => $listener)
                static::registerModelEvent($event, $listener);
        }
    }

    public function getObservableEvents(): vec<string> {
        return Vec\concat(
            vec[
                'retrieved',
                'creating',
                'created',
                'updating',
                'updated',
                'saving',
                'saved',
                'restoring',
                'restored',
                'replicating',
                'trashed',
                'deleting',
                'deleted',
                'forceDeleting',
                'forceDeleted',
            ],
            $this->observables,
        );
    }

    public function setObservableEvents(vec<string> $observables): this {
        $this->observables = $observables;
        return $this;
    }

    public function addObservableEvents(
        ObservableEventNames $observables,
        string ...$more
    ): void {
        $selected = $observables is string
            ? Vec\concat(vec[$observables], $more)
            : $observables;
        $this->observables =
            Vec\unique(Vec\concat($this->observables, $selected));
    }

    public function removeObservableEvents(
        ObservableEventNames $observables,
        string ...$more
    ): void {
        $selected = $observables is string
            ? Vec\concat(vec[$observables], $more)
            : $observables;
        $this->observables = Vec\diff($this->observables, $selected);
    }

    <<__NeedsConcrete>>
    protected static function registerModelEvent(
        string $event,
        ModelEventListener<TModel> $callback,
    ): void {
        $listeners = static::getModelEventListeners();
        $modelListeners = $listeners[nameof static] ?? dict[];
        $eventListeners = $modelListeners[$event] ?? vec[];
        $eventListeners[] = $callback;
        $modelListeners[$event] = $eventListeners;
        $listeners[nameof static] = $modelListeners;
        static::setModelEventListeners($listeners);
    }

    final protected async function dispatchModelEvent(
        string $event,
        bool $halt = true,
    ): Awaitable<bool> {
        if (\Lara\ModelEventContext::isQuiet()) return true;
        return await $this->fireModelEvent($event, $halt);
    }

    protected async function fireModelEvent(
        string $event,
        bool $halt = true,
    ): Awaitable<bool> {
        if (\Lara\ModelEventContext::isQuiet()) return true;
        $listeners =
            static::getModelEventListeners()[nameof static][$event] ?? vec[];
        foreach ($listeners as $listener) {
            $result = $listener($this->modelForEvent());
            if ($result is Awaitable<_>) {
                $response = await $result;
            } else {
                $response = $result;
            }
            if ($response === false) return !$halt;
            if ($halt && $response is nonnull) return true;
        }
        return true;
    }

    <<__NeedsConcrete>>
    public static function retrieved(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('retrieved', $callback);
    }

    <<__NeedsConcrete>>
    public static function saving(ModelEventListener<TModel> $callback): void {
        static::registerModelEvent('saving', $callback);
    }

    <<__NeedsConcrete>>
    public static function saved(ModelEventListener<TModel> $callback): void {
        static::registerModelEvent('saved', $callback);
    }

    <<__NeedsConcrete>>
    public static function updating(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('updating', $callback);
    }

    <<__NeedsConcrete>>
    public static function updated(ModelEventListener<TModel> $callback): void {
        static::registerModelEvent('updated', $callback);
    }

    <<__NeedsConcrete>>
    public static function creating(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('creating', $callback);
    }

    <<__NeedsConcrete>>
    public static function created(ModelEventListener<TModel> $callback): void {
        static::registerModelEvent('created', $callback);
    }

    <<__NeedsConcrete>>
    public static function deleting(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('deleting', $callback);
    }

    <<__NeedsConcrete>>
    public static function deleted(ModelEventListener<TModel> $callback): void {
        static::registerModelEvent('deleted', $callback);
    }

    <<__NeedsConcrete>>
    public static function flushEventListeners(): void {
        $listeners = static::getModelEventListeners();
        unset($listeners[nameof static]);
        static::setModelEventListeners($listeners);
    }

    public static function withoutEvents<T>((function(): T) $callback): T {
        return \Lara\ModelEventContext::without($callback);
    }
}
