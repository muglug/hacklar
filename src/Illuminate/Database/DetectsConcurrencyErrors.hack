namespace Illuminate\Database;

/**
 * Laravel's DetectsConcurrencyErrors: the container's bound detector, or
 * the default one. A QueryException is checked by its message, which
 * starts with the driver's, and by the driver error it wraps.
 */
trait DetectsConcurrencyErrors {
    protected function causedByConcurrencyError(\Throwable $e): bool {
        $container = \Illuminate\Container\Container::getInstance();
        $detector = $container->bound<
            \Illuminate\Contracts\Database\ConcurrencyErrorDetector,
        >()
            ? $container->make<
                \Illuminate\Contracts\Database\ConcurrencyErrorDetector,
            >()
            : new ConcurrencyErrorDetector();
        if ($detector->causedByConcurrencyError($e)) return true;
        $previous = $e->getPrevious();
        return $e is QueryException &&
            $previous is nonnull &&
            $detector->causedByConcurrencyError($previous);
    }
}
