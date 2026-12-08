namespace HackCompat\Broadcasting;

/**
 * The socket an event's broadcast excludes, which Laravel reads from the
 * event's socket property. Illuminate\Broadcasting\InteractsWithSockets
 * implements it.
 */
/* HAKANA_IGNORE[InterfaceSingleImplementor] Stands in for Laravel's method_exists probe; events implement it. */
interface BroadcastsToOthers {
    public function dontBroadcastToCurrentUser(
        ?\Illuminate\Http\Request $request = null,
    ): this;

    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function broadcastToEveryone(): this;

    public function broadcastSocket(): ?string;
}
