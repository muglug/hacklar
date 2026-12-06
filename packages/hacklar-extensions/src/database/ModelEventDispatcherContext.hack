namespace Hacklar;

use type Illuminate\Events\Dispatcher;

abstract final class ModelEventDispatcherContext
    extends \HH\MemoAgnosticImplicitContext {
    const type TData = (function(): Dispatcher<ModelLifecycleEvent>);
    const ctx CRun = [defaults];

    public static function current(): ?Dispatcher<ModelLifecycleEvent> {
        $resolve = parent::get();
        return $resolve is null ? null : $resolve();
    }

    public static function resolveUsing<T>(
        self::TData $resolve,
        (function(): T) $callback,
    ): T {
        return parent::runWith($resolve, $callback);
    }
}
