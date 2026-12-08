namespace Illuminate\Contracts\Broadcasting;

/**
 * Laravel's broadcaster contract. Authentication and broadcasting are
 * asynchronous. Channels arrive as strings: Laravel's broadcasters format
 * Channel objects with (string) themselves, and BroadcastEvent formats them
 * before it calls broadcast(). The payload is a dict.
 */
interface Broadcaster {
    // Authenticate the incoming request for a given channel.
    public function auth(\Illuminate\Http\Request $request): Awaitable<mixed>;

    // Return the valid authentication response.
    public function validAuthenticationResponse(
        \Illuminate\Http\Request $request,
        mixed $result,
    ): Awaitable<mixed>;

    // Broadcast the given event.
    public function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void>;
}
