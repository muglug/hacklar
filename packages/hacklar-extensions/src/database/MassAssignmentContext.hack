namespace Hacklar;

use type HH\Lib\Ref;

// Awaiting an unguarded callback must leave independent work guarded.
abstract final class MassAssignmentContext
    extends \HH\MemoAgnosticImplicitContext {
    const type TData = Ref<bool>;
    const ctx CRun = [defaults];

    public static function current(): ?Ref<bool> {
        return parent::get();
    }

    public static function unguarded<T>((function(): T) $callback): T {
        return parent::runWith(new Ref(true), $callback);
    }
}
