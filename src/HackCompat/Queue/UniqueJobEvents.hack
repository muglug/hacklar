namespace HackCompat\Queue;

use type Illuminate\Events\Dispatcher;
use type Illuminate\Queue\Events\UniqueJobSkipped;

/**
 * Holds the typed dispatcher for UniqueJobSkipped. Laravel dispatches the
 * event through the container's "events" dispatcher; a typed
 * Dispatcher<UniqueJobSkipped> cannot be told apart from other
 * dispatchers in the container, so the container binds this holder, as
 * HackCompat\Bus\BatchEvents does for batch events.
 */
final class UniqueJobEvents {
    public Dispatcher<UniqueJobSkipped> $dispatcher;

    public function __construct(
        ?Dispatcher<UniqueJobSkipped> $dispatcher = null,
    ) {
        $this->dispatcher = $dispatcher ?? new Dispatcher<UniqueJobSkipped>();
    }

    // Dispatch the event when a holder is bound.
    public static async function skipped(
        \Illuminate\Contracts\Container\Container $container,
        \HackCompat\Bus\UniqueJob $job,
    ): Awaitable<void> {
        if (!$container->bound<UniqueJobEvents>()) return;
        await $container->get<UniqueJobEvents>()
            ->dispatcher
            ->dispatch(new UniqueJobSkipped($job));
    }
}
