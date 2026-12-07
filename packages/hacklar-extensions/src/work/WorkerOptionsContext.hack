namespace Hacklar;

use type Illuminate\Queue\WorkerOptions;

abstract final class WorkerOptionsContext
    extends \HH\MemoAgnosticImplicitContext {
    const type TData = WorkerOptions;
    const ctx CRun = [defaults];

    public static function current(): ?WorkerOptions {
        return parent::get();
    }

    public static function work<T>(
        WorkerOptions $options,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        return parent::runWithAsync($options, $callback);
    }
}
