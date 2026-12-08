namespace Illuminate\Broadcasting\Broadcasters;

final class NullBroadcaster extends Broadcaster {
    public async function auth(
        \Illuminate\Http\Request $request,
    ): Awaitable<mixed> {
        return null;
    }

    public async function validAuthenticationResponse(
        \Illuminate\Http\Request $request,
        mixed $result,
    ): Awaitable<mixed> {
        return null;
    }

    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {}
}
