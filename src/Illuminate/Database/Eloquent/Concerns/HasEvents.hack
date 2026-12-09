namespace Illuminate\Database\Eloquent\Concerns;

use namespace HH\Lib\{C, Vec};
use type Illuminate\Database\Eloquent\Attributes\ObservedBy;
use type Illuminate\Database\Eloquent\Model;
use type Illuminate\Events\Dispatcher;
use type Hacklar\{
    EventDecision,
    Executor,
    ModelEventContext,
    ModelEventDispatch,
    ModelEventDispatcherContext,
    ModelLifecycleEvent,
    Transaction,
    ModelObserverProvider,
    ModelObserverRegistration,
    TransactionAwareExecutor,
};

case type ModelEventResult = null | EventDecision | Awaitable<?EventDecision>;
type ModelEventListener<TModel> = (function(TModel): ModelEventResult);
type ModelObserver<TModel> = dict<string, ModelEventListener<TModel>>;
case type ModelObserverDefinition<TModel> = ModelObserver<TModel>
| ModelObserverRegistration;
case type ModelObservers<TModel> = ModelObserverDefinition<TModel>
| vec<ModelObserverDefinition<TModel>>;
type ModelEventRegistry<TModel> =
    dict<string, dict<string, vec<ModelEventListener<TModel>>>>;
case type ObservableEventNames = string | vec<string>;

trait HasEvents<TModel> {
    private vec<string> $observables = vec[];
    private static keyset<string> $observedClasses = keyset[];
    private static keyset<string> $registeringObservers = keyset[];

    abstract protected static function getModelEventListeners(
    ): ModelEventRegistry<TModel>;
    abstract protected static function setModelEventListeners(
        ModelEventRegistry<TModel> $listeners,
    ): void;
    abstract protected function modelForEvent(): TModel;
    abstract public function getConnection(): Executor;

    <<__NeedsConcrete>>
    public static function bootHasEvents(): void {
        $model = nameof static;
        if (C\contains(self::$observedClasses, $model)) return;
        invariant(
            !C\contains(self::$registeringObservers, $model),
            'Circular observer registration for %s',
            $model,
        );
        self::$registeringObservers[] = $model;
        try {
            self::registerObservers(Vec\map(
                static::resolveObserveAttributes(),
                (class<ModelObserverProvider> $observer) ==>
                    $observer::registration(),
            ));
            self::$observedClasses[] = $model;
        } finally {
            unset(self::$registeringObservers[$model]);
        }
    }

    <<__NeedsConcrete>>
    public static function resolveObserveAttributes(
    ): vec<class<ModelObserverProvider>> {
        $classes = vec[];
        $reflection = new \ReflectionClass(static::class);
        while (
            $reflection is \ReflectionClass &&
            $reflection->getName() !== (string)(nameof Model)
        ) {
            $attribute = $reflection->getAttributeClass(ObservedBy::class);
            if ($attribute is nonnull)
                $classes = Vec\concat($attribute->classes, $classes);
            $reflection = $reflection->getParentClass();
        }
        return $classes;
    }

    protected static function customModelEvents(
    ): dict<string, ModelEventDispatch<TModel>> {
        return dict[];
    }

    final public function dispatchesEvents(
    ): dict<string, ModelEventDispatch<TModel>> {
        return static::customModelEvents();
    }

    <<__NeedsConcrete>>
    public static function observe(ModelObservers<TModel> $classes): void {
        static::bootHasEvents();
        self::registerObservers($classes is vec<_> ? $classes : vec[$classes]);
    }

    // Laravel's registerObserver: registers one observer for the class.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    <<__NeedsConcrete>>
    protected static function registerObserver(
        ModelObserverDefinition<TModel> $class,
    ): void {
        self::registerObservers(vec[$class]);
    }

    // Laravel's filterModelEventResults: the listener responses without the
    // listeners that returned nothing.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    protected function filterModelEventResults(
        vec<?EventDecision> $result,
    ): vec<EventDecision> {
        return Vec\filter_nulls($result);
    }

    <<__NeedsConcrete>>
    private static function registerObservers(
        vec<ModelObserverDefinition<TModel>> $observers,
    ): void {
        $model = nameof static;
        $additions = dict[];
        foreach ($observers as $observer) {
            if ($observer is ModelObserverRegistration) {
                $afterCommit = $observer->handlesEventsAfterCommit();
                $callbacks = \HH\Lib\Dict\map_with_key(
                    $observer->listenersFor($model),
                    (string $event, ModelEventListener<nonnull> $listener) ==>
                        $afterCommit &&
                        !C\contains(self::HALTING_OBSERVER_EVENTS, $event)
                            ? self::listenerAfterCommit<TModel>($listener)
                            : (TModel $value): ModelEventResult ==>
                                $listener($value as nonnull),
                );
            } else {
                $callbacks = $observer;
            }
            foreach ($callbacks as $event => $callback) {
                $additions[$event] ??= vec[];
                $additions[$event][] = $callback;
            }
        }
        if (C\is_empty($additions)) return;

        $registry = static::getModelEventListeners();
        $listeners = $registry[$model] ?? dict[];
        foreach ($additions as $event => $callbacks)
            $listeners[$event] =
                Vec\concat($listeners[$event] ?? vec[], $callbacks);
        $registry[$model] = $listeners;
        static::setModelEventListeners($registry);
    }

    // The events an after-commit observer still handles at once, as
    // Laravel's dispatcher leaves them so they can halt the operation.
    const vec<string> HALTING_OBSERVER_EVENTS = vec[
        'creating',
        'updating',
        'saving',
        'deleting',
        'restoring',
        'forceDeleting',
    ];

    // Defers an observer listener until the model's connection commits its
    // open transaction, or runs it now when there is none.
    private static function listenerAfterCommit<T>(
        ModelEventListener<nonnull> $listener,
    ): ModelEventListener<T> {
        return async (T $value): Awaitable<?EventDecision> ==> {
            $model = $value as nonnull;
            $run = async (): Awaitable<void> ==> {
                $result = $listener($model);
                if ($result is Awaitable<_>) await $result;
            };
            $db =
                $model is Model<_, _, _, _, _> ? $model->getConnection() : null;
            if ($db is \Illuminate\Database\Connection) {
                await $db->afterCommit($run);
                return null;
            }
            $tx = $db is TransactionAwareExecutor
                ? $db->currentTransaction()
                : null;
            if ($tx is nonnull && !$tx->isTestBaseline()) {
                $tx->afterCommit($run);
                return null;
            }
            await $run();
            return null;
        };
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
        static::bootHasEvents();
        self::registerObservers(vec[dict[$event => $callback]]);
    }

    public static function getEventDispatcher(
    ): ?Dispatcher<ModelLifecycleEvent> {
        return ModelEventDispatcherContext::current();
    }

    public static function setEventDispatcher<T>(
        Dispatcher<ModelLifecycleEvent> $dispatcher,
        (function(): T) $callback,
    ): T {
        return
            ModelEventDispatcherContext::withDispatcher($dispatcher, $callback);
    }

    public static function unsetEventDispatcher<T>(
        (function(): T) $callback,
    ): T {
        return ModelEventDispatcherContext::withDispatcher(null, $callback);
    }

    private static function modelEventsDisabled(): bool {
        return ModelEventContext::isQuiet() ||
            ModelEventDispatcherContext::isDisabled();
    }

    final protected async function dispatchModelEvent(
        string $event,
        bool $halt = true,
    ): Awaitable<bool> {
        if (self::modelEventsDisabled()) return true;
        $decision = await $this->fireModelEvent($event, $halt);
        return !$decision->isVeto();
    }

    protected async function fireModelEvent(
        string $event,
        bool $halt = true,
    ): Awaitable<EventDecision> {
        if (self::modelEventsDisabled())
            return EventDecision::allow();
        $result = await $this->fireCustomModelEvent($event, $halt);
        if ($result is EventDecision) return $result;
        if (self::hasModelEventResult($result)) return EventDecision::allow();

        $listeners =
            static::getModelEventListeners()[nameof static][$event] ?? vec[];
        foreach ($listeners as $listener) {
            $result = $listener($this->modelForEvent());
            if ($result is Awaitable<_>) {
                $response = await $result;
            } else {
                $response = $result;
            }
            if ($response is null) continue;
            if ($halt) return $response;
            if ($response->isVeto()) return EventDecision::allow();
        }

        $dispatcher = self::getEventDispatcher();
        if ($dispatcher is null) return EventDecision::allow();
        $notification = new ModelLifecycleEvent($event, nameof static, $this);
        $transaction = $this->modelEventTransaction();
        if ($halt) {
            $response = await $dispatcher->until($notification, $transaction);
            return
                $response is EventDecision ? $response : EventDecision::allow();
        }
        await $dispatcher->dispatch($notification, $transaction);
        return EventDecision::allow();
    }

    protected async function fireCustomModelEvent(
        string $event,
        bool $halt,
    ): Awaitable<mixed> {
        $custom = $this->dispatchesEvents()[$event] ?? null;
        if ($custom is null) return null;
        return await $custom->fire(
            $this->modelForEvent(),
            $halt,
            $this->modelEventTransaction(),
        );
    }

    private function modelEventTransaction(): ?Transaction {
        $db = $this->getConnection();
        return
            $db is TransactionAwareExecutor ? $db->currentTransaction() : null;
    }

    private static function hasModelEventResult(mixed $result): bool {
        if ($result is vec<_> || $result is dict<_, _>)
            return C\any($result, $value ==> $value is nonnull);
        return \HH\legacy_is_truthy($result);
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
    public static function replicating(
        ModelEventListener<TModel> $callback,
    ): void {
        static::registerModelEvent('replicating', $callback);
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
    public static function forgetModelEventListeners(
        ObservableEventNames $events,
        string ...$more
    ): void {
        $registry = static::getModelEventListeners();
        $model = nameof static;
        $listeners = $registry[$model] ?? dict[];
        if (C\is_empty($listeners)) return;
        $selected =
            $events is string ? Vec\concat(vec[$events], $more) : $events;
        foreach ($selected as $event)
            unset($listeners[$event]);
        if (C\is_empty($listeners)) unset($registry[$model]);
        else $registry[$model] = $listeners;
        static::setModelEventListeners($registry);
    }

    <<__NeedsConcrete>>
    public static function flushEventListeners(): void {
        $listeners = static::getModelEventListeners();
        unset($listeners[nameof static]);
        static::setModelEventListeners($listeners);
        foreach (static::customModelEvents() as $event)
            $event->forget();
    }

    public static function withoutEvents<T>((function(): T) $callback): T {
        return ModelEventContext::without($callback);
    }
}
