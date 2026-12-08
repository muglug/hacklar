namespace Illuminate\Contracts\Broadcasting;

/**
 * Events implementing this are broadcast when they are dispatched. Laravel's
 * broadcastOn() may return a channel, a channel name or a list of either;
 * Hack returns a vec of channels (new Channel('name') for a plain name).
 * The optional broadcastAs(), broadcastWith(), broadcastWhen() and
 * broadcastQueue() methods Laravel looks for with method_exists are the
 * HackCompat\Broadcasting interfaces.
 */
interface ShouldBroadcast {
    // Get the channels the event should broadcast on.
    public function broadcastOn(): vec<\Illuminate\Broadcasting\Channel>;
}
