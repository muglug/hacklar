namespace Illuminate\Queue;

use type Hacklar\QueuedCommand;

// A route is a queue name, or a (connection, queue) pair, as Laravel stores
// a string or a two-element array.
case type QueueRoute = string | (?string, ?string);
// One job name, or job names mapped to their routes.
case type QueueRouteClasses = string | dict<string, QueueRoute>;
// One queue name, or queue names mapped to the queues they forward to.
case type QueueForwards = string | dict<string, ?string>;

// Default connections and queues for jobs, keyed by job name, and queue
// forwards. Laravel keys routes by class, parent, interface and trait;
// queued commands here are named entries, so a route matches the entry's
// name. Laravel resolves backed enums with enum_value; a Hack enum declared
// `as string` is passed as its string value.
final class QueueRoutes {
    private dict<string, QueueRoute> $routes = dict[];
    private dict<string, (?string, ?string)> $forwards = dict[];

    public function getConnection(QueuedCommand $queueable): ?string {
        $route = $this->getRoute($queueable);
        if ($route is nonnull) return $route is string ? null : $route[0];
        if ($this->forwards === dict[]) return null;
        return $this->forwardedConnection($queueable->queue);
    }

    protected function forwardedConnection(?string $queue): ?string {
        if ($queue is null) return null;
        return ($this->forwards[$queue] ?? null)[0] ?? null;
    }

    public function getQueue(QueuedCommand $queueable): ?string {
        $route = $this->getRoute($queueable);
        if ($route is null) return null;
        return $route is string ? $route : $route[1];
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

    public function getRoute(QueuedCommand $queueable): ?QueueRoute {
        return $this->routes[$queueable->entry['name']] ?? null;
    }

    public function set(
        QueueRouteClasses $class,
        ?string $queue = null,
        ?string $connection = null,
    ): void {
        $routes = $class is string
            ? dict[$class => tuple($connection, $queue)]
            : $class;
        foreach ($routes as $from => $to)
            $this->routes[$from] = $to;
    }

    public function forward(
        QueueForwards $queue,
        ?string $to = null,
        ?string $connection = null,
    ): void {
        $forwards = $queue is string ? dict[$queue => $to] : $queue;
        foreach ($forwards as $from => $destination)
            $this->forwards[$from] = tuple($connection, $destination);
    }

    public function all(): dict<string, QueueRoute> {
        return $this->routes;
    }
}
