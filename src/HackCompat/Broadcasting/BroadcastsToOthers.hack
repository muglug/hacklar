namespace HackCompat\Broadcasting;

/**
 * The socket an event's broadcast excludes, which Laravel reads from the
 * event's socket property. Illuminate\Broadcasting\InteractsWithSockets
 * implements it.
 */
interface BroadcastsToOthers {
    public function dontBroadcastToCurrentUser(
        ?\Illuminate\Http\Request $request = null,
    ): this;

    public function broadcastToEveryone(): this;

    public function broadcastSocket(): ?string;
}
