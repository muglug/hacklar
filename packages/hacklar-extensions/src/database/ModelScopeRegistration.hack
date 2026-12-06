namespace Hacklar;

interface ModelScopeProvider {
    public static function registration(): ModelScopeRegistration;
}

final class ModelScopeRegistration {
    private function __construct(
        private classname<nonnull> $model,
        private (function(nonnull): void) $register,
    ) {}

    public static function forModel<<<__Enforceable>> reify TModel as nonnull>(
        (function(TModel): void) $register,
    ): ModelScopeRegistration {
        return new ModelScopeRegistration(
            \HH\ReifiedGenerics\get_classname<TModel>(),
            (nonnull $model): void ==> {
                $register($model as TModel);
            },
        );
    }

    public function prepareFor(nonnull $model): (function(): void) {
        if (!\is_a($model, (string)$this->model)) {
            throw new \InvalidArgumentException(\HH\Lib\Str\format(
                'The global scope for %s cannot be registered on %s',
                (string)$this->model,
                \get_class($model),
            ));
        }
        return () ==> ($this->register)($model);
    }
}
