namespace HackCompat\Database;

// The model classes whose owner touches are suppressed, for Laravel's
// Model::withoutTouchingOn(). Laravel keeps a static list for the duration
// of the callback; here the list follows only the callback's async
// descendants, as Hacklar\TimestampContext does for timestamps.
abstract final class TouchContext extends \HH\MemoAgnosticImplicitContext {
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
