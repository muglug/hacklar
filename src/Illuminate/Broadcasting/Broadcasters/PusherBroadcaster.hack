namespace Illuminate\Broadcasting\Broadcasters;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Broadcasting\{Pusher, PusherApiErrorException};

/**
 * Laravel's Pusher broadcaster, also used for Reverb. The Pusher SDK is
 * HackCompat\Broadcasting\Pusher, a client for the same HTTP API.
 * Subscriptions are authorized for the request's channel_name and
 * socket_id; a presence member's ID is the user's broadcast identifier.
 */
final class PusherBroadcaster extends Broadcaster {
    use UsePusherChannelConventions;

    // Create a new broadcaster instance.
    public function __construct(
        protected Pusher $pusher,
        protected bool $allowJsonp = false,
    ) {}

    // Resolve the authenticated user payload for an incoming connection request.
    <<__Override>>
    public async function resolveAuthenticatedUser(
        \Illuminate\Http\Request $request,
    ): Awaitable<mixed> {
        $user = await parent::resolveAuthenticatedUser($request);
        if ($user is null || $user === false) return null;
        return $this->pusher->authenticateUser(self::socketId($request), $user);
    }

    // Authenticate the incoming request for a given channel.
    public async function auth(
        \Illuminate\Http\Request $request,
    ): Awaitable<mixed> {
        $name = self::channelName($request);
        if ($name is null) throw self::accessDenied();
        $channelName = $this->normalizeChannelName($name);
        if (
            $name === '' ||
            (
                $this->isGuardedChannel($name) &&
                $this->retrieveUser($request, $channelName) is null
            )
        )
            throw self::accessDenied();
        return await $this->verifyUserCanAccessChannel($request, $channelName);
    }

    // Return the valid authentication response.
    public async function validAuthenticationResponse(
        \Illuminate\Http\Request $request,
        mixed $result,
    ): Awaitable<mixed> {
        $name = self::channelName($request) ?? '';
        if (Str\starts_with($name, 'private')) {
            return $this->decodePusherResponse(
                $request,
                $this->pusher
                    ->authorizeChannel($name, self::socketId($request)),
            );
        }
        $channelName = $this->normalizeChannelName($name);
        $user = $this->retrieveUser($request, $channelName);
        return $this->decodePusherResponse(
            $request,
            $this->pusher->authorizePresenceChannel(
                $name,
                self::socketId($request),
                self::broadcastIdentifier($user),
                $result,
            ),
        );
    }

    // Decode the given Pusher response.
    protected function decodePusherResponse(
        \Illuminate\Http\Request $request,
        string $response,
    ): mixed {
        $decoded = \json_decode($response, true, 512, \JSON_FB_HACK_ARRAYS);
        $callback = $request->input('callback');
        if (!($callback is string) || $callback === '' || !$this->allowJsonp)
            return $decoded;
        return \Illuminate\Http\Response::json($decoded)
            ->withCallback($callback);
    }

    // Broadcast the given event.
    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        $socket = $payload['socket'] ?? null;
        unset($payload['socket']);
        $parameters = $socket is string ? dict['socket_id' => $socket] : dict[];
        list($encrypted, $plain) = Vec\partition(
            $this->formatChannels($channels),
            $channel ==> Str\starts_with($channel, 'private-encrypted-'),
        );
        try {
            foreach (Vec\chunk($plain, 100) as $chunk)
                await $this->pusher
                    ->trigger($chunk, $event, $payload, $parameters);
            foreach ($encrypted as $channel)
                await $this->pusher
                    ->trigger(vec[$channel], $event, $payload, $parameters);
        } catch (PusherApiErrorException $e) {
            throw new \Illuminate\Broadcasting\BroadcastException(
                'Pusher error: '.$e->getMessage().'.',
                (int)$e->getCode(),
                $e,
            );
        }
    }

    // Get the Pusher SDK instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getPusher(): Pusher {
        return $this->pusher;
    }

    // Set the Pusher SDK instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setPusher(Pusher $pusher): void {
        $this->pusher = $pusher;
    }

    private static function socketId(
        \Illuminate\Http\Request $request,
    ): string {
        $socket = $request->input('socket_id');
        if (!($socket is string))
            throw new \Hacklar\HttpError(422, 'Invalid socket id');
        return $socket;
    }
}
