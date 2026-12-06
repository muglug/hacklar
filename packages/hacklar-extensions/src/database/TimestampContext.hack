namespace Hacklar;

// Timestamp suppression follows only the callback's async descendants.
abstract final class TimestampContext extends \HH\MemoAgnosticImplicitContext {
    const type TData = keyset<string>;
    const ctx CRun = [defaults];

    public static function ignores(string $class): bool {
        foreach (parent::get() ?? keyset[] as $ignored) {
            if ($class === $ignored || \is_subclass_of($class, $ignored))
                return true;
        }
        return false;
    }

    public static function without<T>(
        vec<string> $models,
        (function(): Awaitable<T>) $callback,
    ): Awaitable<T> {
        $ignored = parent::get() ?? keyset[];
        foreach ($models as $model)
            $ignored[] = $model;
        return parent::runWithAsync($ignored, $callback);
    }
}
