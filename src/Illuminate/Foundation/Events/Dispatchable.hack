namespace Illuminate\Foundation\Events;

/**
 * Laravel's Dispatchable trait for events. Laravel's static
 * dispatch(...$arguments) builds the event with `new static(...)` and
 * sends it through the global dispatcher; Hack cannot forward typed
 * constructor arguments, and events here go through dispatchers typed to
 * their event. So an event names its dispatcher (dispatcher()) and is
 * dispatched once built: (new OrderShipped($order))->dispatch().
 * dispatchIf/dispatchUnless take a bool. broadcast() is an instance
 * method too, and needs an event implementing ShouldBroadcast.
 */
trait Dispatchable {
    // The dispatcher this event class is sent through.
    abstract public static function dispatcher(
    ): \Illuminate\Events\Dispatcher<this>;

    // Dispatch the event and return the listeners' responses.
    public function dispatch(): Awaitable<?vec<mixed>> {
        return static::dispatcher()->dispatch($this);
    }

    // Begin broadcasting the event through the broadcast manager; await
    // the pending broadcast's dispatch().
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function broadcast(): \Illuminate\Broadcasting\PendingBroadcast {
        if (!($this is \Illuminate\Contracts\Broadcasting\ShouldBroadcast))
            throw new \LogicException(
                (nameof static).' does not implement ShouldBroadcast.',
            );
        return \Illuminate\Support\Facades\Broadcast::event($this);
    }

    // Dispatch the event if the given truth test passes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function dispatchIf(bool $boolean): Awaitable<?vec<mixed>> {
        if (!$boolean) return null;
        return await $this->dispatch();
    }

    // Dispatch the event unless the given truth test passes.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function dispatchUnless(
        bool $boolean,
    ): Awaitable<?vec<mixed>> {
        if ($boolean) return null;
        return await $this->dispatch();
    }
}
