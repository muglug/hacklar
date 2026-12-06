namespace Hacklar;

use type Illuminate\Events\Dispatcher;

final class ModelEventDispatch<TModel> {
    private function __construct(
        private (function(TModel, bool, ?Transaction): Awaitable<mixed>) $send,
        private (function(): void) $clear,
    ) {}

    public static function using<TEventModel, TEvent>(
        Dispatcher<TEvent> $dispatcher,
        (function(TEventModel): TEvent) $event,
    ): ModelEventDispatch<TEventModel> {
        return new ModelEventDispatch(
            async (
                TEventModel $model,
                bool $halt,
                ?Transaction $transaction,
            ) ==> {
                $payload = $event($model);
                if ($halt)
                    return await $dispatcher->until($payload, $transaction);
                return await $dispatcher->dispatchResponses(
                    $payload,
                    $transaction,
                );
            },
            () ==> $dispatcher->forget(),
        );
    }

    public function fire(
        TModel $model,
        bool $halt,
        ?Transaction $transaction,
    ): Awaitable<mixed> {
        return ($this->send)($model, $halt, $transaction);
    }

    public function forget(): void {
        ($this->clear)();
    }
}
