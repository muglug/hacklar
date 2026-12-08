namespace Illuminate\Broadcasting\Broadcasters;

final class NullBroadcaster extends Broadcaster {
    public async function auth(
        \Illuminate\Http\Request $_request,
    ): Awaitable<mixed> {
        return null;
    }

    public async function validAuthenticationResponse(
        \Illuminate\Http\Request $_request,
        mixed $_result,
    ): Awaitable<mixed> {
        return null;
    }

    public async function broadcast(
        vec<string> $_channels,
        string $_event,
        dict<string, mixed> $_payload = dict[],
    ): Awaitable<void> {}
}
