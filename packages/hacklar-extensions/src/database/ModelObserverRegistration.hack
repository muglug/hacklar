namespace Hacklar;

use namespace HH\Lib\Dict;
use type Illuminate\Database\Eloquent\Concerns\{
    ModelEventListener,
    ModelEventResult,
    ModelObserver,
};

interface ModelObserverProvider {
    public static function registration(): ModelObserverRegistration;
}

final class ModelObserverRegistration {
    private function __construct(
        private classname<nonnull> $model,
        private ModelObserver<nonnull> $listeners,
    ) {}

    public static function forModel<<<__Enforceable>> reify TModel as nonnull>(
        ModelObserver<TModel> $listeners,
    ): ModelObserverRegistration {
        return new ModelObserverRegistration(
            \HH\ReifiedGenerics\get_classname<TModel>(),
            Dict\map(
                $listeners,
                (ModelEventListener<TModel> $listener) ==> (
                    nonnull $model,
                ): ModelEventResult ==> $listener($model as TModel),
            ),
        );
    }

    public function listenersFor(
        classname<nonnull> $model,
    ): ModelObserver<nonnull> {
        if (!\is_a((string)$model, (string)$this->model, true)) {
            throw new \InvalidArgumentException(\HH\Lib\Str\format(
                'The observer for %s cannot observe %s',
                (string)$this->model,
                (string)$model,
            ));
        }
        return $this->listeners;
    }
}
