namespace Hacklar;

use type Illuminate\Support\Defer\DeferredCallbackCollection;

abstract final class AfterResponseContext
    extends \HH\MemoAgnosticImplicitContext {
    const type TData =
        (?DeferredCallbackCollection, (function(\Throwable): void));
    const ctx CRun = [defaults];

    public static function current(): ?this::TData {
        return parent::get();
    }

    public static function withCallbacks<T>(
        ?DeferredCallbackCollection $callbacks,
        (function(\Throwable): void) $report,
        (function(): Awaitable<T>) $work,
    ): Awaitable<T> {
        return parent::runWithAsync(tuple($callbacks, $report), $work);
    }
}
