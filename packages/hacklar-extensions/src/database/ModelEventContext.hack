namespace Hacklar;

// Quiet model operations silence only the callback and its async descendants.
abstract final class ModelEventContext extends \HH\MemoAgnosticImplicitContext {
    const type TData = bool;
    const ctx CRun = [defaults];

    public static function isQuiet(): bool {
        return parent::get() ?? false;
    }

    public static function without<T>((function(): T) $callback): T {
        return parent::runWith(true, $callback);
    }
}
