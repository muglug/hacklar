namespace Illuminate\Database;

// Laravel's DetectsLostConnections: the container's bound detector, or the
// default one.
trait DetectsLostConnections {
    protected function causedByLostConnection(\Throwable $e): bool {
        $container = \Illuminate\Container\Container::getInstance();
        $detector = $container->bound<
            \Illuminate\Contracts\Database\LostConnectionDetector,
        >()
            ? $container->make<
                \Illuminate\Contracts\Database\LostConnectionDetector,
            >()
            : new LostConnectionDetector();
        return $detector->causedByLostConnection($e);
    }
}
