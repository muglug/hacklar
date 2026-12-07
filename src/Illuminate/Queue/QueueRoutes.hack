namespace Illuminate\Queue;

use type Hacklar\QueuedCommand;

// Default connections and queues for jobs, keyed by job name, and queue
// forwards. Laravel keys routes by class, parent and interface; queued
// commands here are named entries, so a route matches the entry's name.
final class QueueRoutes {
    private dict<string, (?string, ?string)> $routes = dict[];
    private dict<string, (?string, ?string)> $forwards = dict[];

    public function getConnection(QueuedCommand $queueable): ?string {
        $route = $this->getRoute($queueable);
        if ($route is nonnull) return $route[0];
        return $this->forwardedConnection($queueable->queue);
    }

    protected function forwardedConnection(?string $queue): ?string {
        if ($queue is null) return null;
        return ($this->forwards[$queue] ?? null)[0] ?? null;
    }

    public function getQueue(QueuedCommand $queueable): ?string {
        return $this->getRoute($queueable)[1] ?? null;
    }

    // The queue that work for $queue goes to on $connection.
    public function forwardedQueue(
        string $queue,
        ?string $connection = null,
    ): string {
        $forward = $this->forwards[$queue] ?? null;
        if ($forward is null) return $queue;
        list($forwardConnection, $forwardQueue) = $forward;
        return $forwardConnection is null || $forwardConnection === $connection
            ? $forwardQueue ?? $queue
            : $queue;
    }

    public function getRoute(QueuedCommand $queueable): ?(?string, ?string) {
        return $this->routes[$queueable->entry['name']] ?? null;
    }

    public function set(
        string $class,
        ?string $queue = null,
        ?string $connection = null,
    ): void {
        $this->routes[$class] = tuple($connection, $queue);
    }

    public function forward(
        string $queue,
        ?string $to = null,
        ?string $connection = null,
    ): void {
        $this->forwards[$queue] = tuple($connection, $to);
    }

    public function all(): dict<string, (?string, ?string)> {
        return $this->routes;
    }
}
