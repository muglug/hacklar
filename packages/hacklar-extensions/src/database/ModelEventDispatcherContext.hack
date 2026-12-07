namespace Hacklar;

use type Illuminate\Events\Dispatcher;

type ModelEventDispatcherResolver =
    (function(): Dispatcher<ModelLifecycleEvent>);

abstract final class ModelEventDispatcherContext
    extends \HH\MemoAgnosticImplicitContext {
    const type TData = shape(
        'resolve' => ?ModelEventDispatcherResolver,
        'override' => bool,
    );
    const ctx CRun = [defaults];

    public static function current(): ?Dispatcher<ModelLifecycleEvent> {
        $scope = parent::get();
        $resolve = $scope['resolve'] ?? null;
        return $resolve is null ? null : $resolve();
    }

    public static function isDisabled(): bool {
        $scope = parent::get();
        return $scope is nonnull && $scope['resolve'] is null;
    }

    public static function withDispatcher<T>(
        ?Dispatcher<ModelLifecycleEvent> $dispatcher,
        (function(): T) $callback,
    ): T {
        $resolve = $dispatcher is null ? null : () ==> $dispatcher;
        return parent::runWith(
            shape('resolve' => $resolve, 'override' => true),
            $callback,
        );
    }

    public static function resolveUsing<T>(
        ModelEventDispatcherResolver $resolve,
        (function(): T) $callback,
    ): T {
        // An explicit override covers the callback's own HTTP and console entry points.
        $scope = parent::get();
        if ($scope is nonnull && $scope['override']) return $callback();
        return parent::runWith(
            shape('resolve' => $resolve, 'override' => false),
            $callback,
        );
    }
}
