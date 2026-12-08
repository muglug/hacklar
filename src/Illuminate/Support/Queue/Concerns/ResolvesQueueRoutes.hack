namespace Illuminate\Support\Queue\Concerns;

use type Illuminate\Container\Container;
use type Illuminate\Queue\QueueRoutes;
use type Hacklar\QueuedCommand;

/**
 * Laravel's ResolvesQueueRoutes: the connection and queue routed for a
 * queued command, from the QueueRoutes bound in the global container
 * (Laravel's 'queue.routes'), or none when it is not bound.
 */
/* HAKANA_IGNORE[UnusedTrait] Laravel API. */
trait ResolvesQueueRoutes {
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveConnectionFromQueueRoute(
        QueuedCommand $queueable,
    ): ?string {
        return $this->queueRoutes()->getConnection($queueable);
    }

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function resolveQueueFromQueueRoute(
        QueuedCommand $queueable,
    ): ?string {
        return $this->queueRoutes()->getQueue($queueable);
    }

    protected function queueRoutes(): QueueRoutes {
        $container = Container::getInstance();
        return $container->bound<QueueRoutes>()
            ? $container->make<QueueRoutes>()
            : new QueueRoutes();
    }
}
