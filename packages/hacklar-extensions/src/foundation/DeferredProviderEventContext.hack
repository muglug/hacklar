namespace Hacklar;

use namespace HH\Lib\{C, Vec};
use type HH\Lib\Ref;
use type Illuminate\Foundation\Application;

type DeferredEventRegistrationUndo = (function(): void);
type DeferredEventActivation = (int, (function(): void));

abstract final class DeferredProviderEventContext
    extends \HH\MemoAgnosticImplicitContext {
    const type TData = shape(
        'app' => Application,
        'undo' => ?Ref<vec<DeferredEventRegistrationUndo>>,
    );
    const ctx CRun = [defaults];
    private static int $nextPosition = 0;

    public static function reservePosition(): int {
        // Comparable registration positions let each typed dispatcher build its own snapshot.
        $position = self::$nextPosition;
        self::$nextPosition++;
        return $position;
    }

    public static function withApplication<T>(
        Application $app,
        (function(): T) $callback,
    ): T {
        $scope = parent::get();
        if ($scope is nonnull && self::isCurrentApp($scope['app'], $app))
            return $callback();
        return parent::runWith(shape('app' => $app, 'undo' => null), $callback);
    }

    public static function activations(
        mixed $event,
    ): vec<DeferredEventActivation> {
        $scope = parent::get();
        return $scope is null
            ? vec[]
            : $scope['app']->deferredEventActivations($event);
    }

    public static function onRollback(
        DeferredEventRegistrationUndo $undo,
    ): void {
        $journal = parent::get()['undo'] ?? null;
        if ($journal is nonnull) $journal->value[] = $undo;
    }

    public static function transaction(
        Application $app,
        (function(): void) $callback,
    ): void {
        $scope = parent::get();
        $journal = $scope is nonnull && self::isCurrentApp($scope['app'], $app)
            ? $scope['undo']
            : null;
        if ($journal is nonnull) {
            self::runRegistration($journal, $callback);
            return;
        }

        $journal = new Ref<vec<DeferredEventRegistrationUndo>>(vec[]);
        parent::runWith(
            shape('app' => $app, 'undo' => $journal),
            () ==> self::runRegistration($journal, $callback),
        );
    }

    private static function runRegistration(
        Ref<vec<DeferredEventRegistrationUndo>> $journal,
        (function(): void) $callback,
    ): void {
        $start = C\count($journal->value);
        try {
            $callback();
        } catch (\Throwable $failure) {
            for ($i = C\count($journal->value) - 1; $i >= $start; $i--) {
                $undo = $journal->value[$i];
                $undo();
            }
            $journal->value = Vec\take($journal->value, $start);
            throw $failure;
        }
    }

    private static function isCurrentApp(
        Application $current,
        Application $app,
    ): bool {
        return \spl_object_hash($current) === \spl_object_hash($app);
    }
}
