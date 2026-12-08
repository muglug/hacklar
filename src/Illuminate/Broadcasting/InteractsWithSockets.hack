namespace Illuminate\Broadcasting;

/**
 * Laravel's InteractsWithSockets. dontBroadcastToCurrentUser() reads the
 * X-Socket-ID header of the given request, or of the container's request
 * when none is given (Laravel reads the bound request).
 */
trait InteractsWithSockets
    implements \HackCompat\Broadcasting\BroadcastsToOthers {
    // The socket ID for the user that raised the event.
    public ?string $socket = null;

    // Exclude the current user from receiving the broadcast.
    public function dontBroadcastToCurrentUser(
        ?\Illuminate\Http\Request $request = null,
    ): this {
        $this->socket = BroadcastManager::socketFrom($request);
        return $this;
    }

    // Broadcast the event to everyone.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function broadcastToEveryone(): this {
        $this->socket = null;
        return $this;
    }

    // Hack-only: the socket to exclude.
    public function broadcastSocket(): ?string {
        return $this->socket;
    }
}
