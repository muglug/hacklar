namespace Illuminate\Broadcasting\Broadcasters;

use namespace HH\Lib\{Str, Vec};
use type HackCompat\Broadcasting\{Ably, AblyException};
use type Illuminate\Http\Request;

/**
 * Laravel's Ably broadcaster. The Ably SDK is HackCompat\Broadcasting\Ably,
 * a client for the same REST API. Subscriptions are signed with the API
 * key for the request's channel_name and socket_id; a presence member's ID
 * is the user's broadcast identifier. buildAblyMessage() returns the
 * message's fields where Laravel builds the SDK's Message object.
 */
<<__Sealed(Ably2Broadcaster::class)>>
class AblyBroadcaster extends Broadcaster {
    // Create a new broadcaster instance.
    public function __construct(protected Ably $ably) {}

    // Authenticate the incoming request for a given channel.
    public async function auth(Request $request): Awaitable<mixed> {
        $name = self::channelName($request) ?? '';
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
        Request $request,
        mixed $result,
    ): Awaitable<mixed> {
        $name = self::channelName($request) ?? '';
        $socket = $request->input('socket_id');
        $socketId = $socket is string ? $socket : '';
        if (Str\starts_with($name, 'private')) {
            $signature = $this->generateAblySignature($name, $socketId);
            return dict['auth' => $this->getPublicToken().':'.$signature];
        }
        $channelName = $this->normalizeChannelName($name);
        $user = $this->retrieveUser($request, $channelName);
        $userData = dict['user_id' => self::broadcastIdentifier($user)];
        if ($result is nonnull && $result !== false && $result !== vec[])
            $userData['user_info'] = $result;
        $signature = $this->generateAblySignature($name, $socketId, $userData);
        return dict[
            'auth' => $this->getPublicToken().':'.$signature,
            'channel_data' => \json_encode($userData),
        ];
    }

    // Generate the signature needed for Ably authentication headers.
    public function generateAblySignature(
        string $channelName,
        string $socketId,
        ?dict<string, mixed> $userData = null,
    ): string {
        return \hash_hmac(
            'sha256',
            $socketId.
            ':'.
            $channelName.
            ($userData is null ? '' : ':'.\json_encode($userData)),
            $this->getPrivateToken(),
        ) as string;
    }

    // Broadcast the given event.
    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        try {
            foreach ($this->formatChannels($channels) as $channel) {
                $message = $this->buildAblyMessage($event, $payload);
                await $this->ably->publish(
                    $channel,
                    $message['name'],
                    $message['data'],
                    $message['connectionKey'],
                );
            }
        } catch (AblyException $e) {
            throw new \Illuminate\Broadcasting\BroadcastException(
                'Ably error: '.$e->getMessage(),
            );
        }
    }

    // Build an Ably message object for broadcasting.
    protected function buildAblyMessage(
        string $event,
        dict<string, mixed> $payload = dict[],
    ): shape(
        'name' => string,
        'data' => dict<string, mixed>,
        'connectionKey' => ?string,
    ) {
        $socket = $payload['socket'] ?? null;
        return shape(
            'name' => $event,
            'data' => $payload,
            'connectionKey' => $socket is string ? $socket : null,
        );
    }

    // Return true if the channel is protected by authentication.
    public function isGuardedChannel(string $channel): bool {
        return Str\starts_with($channel, 'private-') ||
            Str\starts_with($channel, 'presence-');
    }

    // Remove prefix from channel name.
    public function normalizeChannelName(string $channel): string {
        if (Str\starts_with($channel, 'private-'))
            return Str\strip_prefix($channel, 'private-');
        if (Str\starts_with($channel, 'presence-'))
            return Str\strip_prefix($channel, 'presence-');
        return $channel;
    }

    // Format the channel array into an array of strings.
    <<__Override>>
    protected function formatChannels(vec<string> $channels): vec<string> {
        return Vec\map($channels, $channel ==> {
            if (Str\starts_with($channel, 'private-'))
                return 'private:'.Str\strip_prefix($channel, 'private-');
            if (Str\starts_with($channel, 'presence-'))
                return 'presence:'.Str\strip_prefix($channel, 'presence-');
            return 'public:'.$channel;
        });
    }

    // Get the public token value from the Ably key.
    protected function getPublicToken(): string {
        $key = $this->ably->key();
        $colon = Str\search($key, ':');
        return $colon is null ? $key : Str\slice($key, 0, $colon);
    }

    // Get the private token value from the Ably key.
    protected function getPrivateToken(): string {
        $key = $this->ably->key();
        $colon = Str\search($key, ':');
        return $colon is null ? $key : Str\slice($key, $colon + 1);
    }

    // Get the underlying Ably SDK instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getAbly(): Ably {
        return $this->ably;
    }

    // Set the underlying Ably SDK instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setAbly(Ably $ably): void {
        $this->ably = $ably;
    }
}
