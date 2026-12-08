namespace HackCompat\Bus;

use type Illuminate\Events\Dispatcher;

/**
 * Holds the typed dispatcher for batch events. Laravel's Batch and
 * PendingBatch resolve the event dispatcher from the container when it is
 * bound; the container keys services by class and a typed
 * Dispatcher<BatchEvent> cannot be told apart from other dispatchers, so
 * the container binds this holder instead.
 */
final class BatchEvents {
    public Dispatcher<\Illuminate\Bus\BatchEvent> $dispatcher;

    public function __construct(
        ?Dispatcher<\Illuminate\Bus\BatchEvent> $dispatcher = null,
    ) {
        $this->dispatcher =
            $dispatcher ?? new Dispatcher<\Illuminate\Bus\BatchEvent>();
    }

    // The bound batch event dispatcher, if any.
    public static function resolve(
        \Illuminate\Contracts\Container\Container $container,
    ): ?Dispatcher<\Illuminate\Bus\BatchEvent> {
        return $container->bound<BatchEvents>()
            ? $container->get<BatchEvents>()->dispatcher
            : null;
    }
}
