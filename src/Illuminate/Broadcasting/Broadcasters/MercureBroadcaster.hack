namespace Illuminate\Broadcasting\Broadcasters;

use namespace HH\Lib\{C, Str, Vec};
use type HackCompat\Broadcasting\{
    MercureAuthorization,
    MercureException,
    MercureGrant,
    MercureHub,
    MercureUpdate,
};
use type Illuminate\Broadcasting\BroadcastException;
use type Illuminate\Broadcasting\Mercure\ChannelEncrypter;
use type Illuminate\Http\{JsonResponse, Request};

/**
 * Laravel's Mercure broadcaster. The hub is HackCompat\Broadcasting\
 * MercureHub, which publishes over HTTP; Symfony Mercure's built-in
 * FrankenPHP hub is not ported, so a hub URL is required. auth() takes
 * the request's channel_names, authorizes each guarded channel and
 * returns the channels with the subscriber cookie, whose JWT grants the
 * authorized topics. A denied channel is the Hacklar\HttpError(403) the
 * channel check throws, the counterpart of AccessDeniedHttpException.
 */
final class MercureBroadcaster extends Broadcaster {
    use UsePusherChannelConventions;

    // Create a new broadcaster instance.
    public function __construct(
        protected MercureHub $hub,
        protected int $expiration = 300,
        protected ?ChannelEncrypter $encrypter = null,
        protected string $topicPrefix = 'https://laravel.alt/echo/',
        protected bool $clientEvents = true,
    ) {
        $this->exemptCookieFromEncryption();
    }

    // Authenticate the incoming request for the requested channels.
    public async function auth(Request $request): Awaitable<mixed> {
        $input = $request->input('channel_names', vec[]);
        $names = vec[];
        if ($input is Traversable<_>) {
            foreach ($input as $name) {
                if (!($name is string)) throw self::accessDenied();
                $names[] = $name;
            }
        }
        if (C\is_empty($names) || C\count($names) > 100)
            throw self::accessDenied();

        $responseChannels = vec[];
        $privateTopics = vec[];
        $presenceGrants = vec[];
        $whisperTopics = vec[];
        $user = null;

        foreach (Vec\unique($names) as $channelName) {
            $responseChannel = dict['name' => $channelName];
            if (!$this->isGuardedChannel($channelName)) {
                // Public: delivery is gated by the update's private flag,
                // not by a grant here.
                $responseChannels[] = $responseChannel;
                continue;
            }
            $normalized = $this->normalizeChannelName($channelName);
            try {
                $channelUser = $this->retrieveUser($request, $normalized);
                if ($channelUser is null) throw self::accessDenied();
                /* HAKANA_IGNORE[AwaitVariableDefinedOutsideIf] The check must run for every guarded channel. */
                $result = await $this->verifyUserCanAccessChannel(
                    $request,
                    $normalized,
                );
            } catch (\Hacklar\HttpError $e) {
                if ($e->status !== 403) throw $e;
                $responseChannel['denied'] = true;
                $responseChannels[] = $responseChannel;
                continue;
            }
            $user ??= $channelUser;

            if (Str\starts_with($channelName, 'private-encrypted-')) {
                $encrypter = $this->encrypter;
                if ($encrypter is null)
                    throw new BroadcastException(Str\format(
                        'Mercure broadcasting requires an "encryption_key" configuration value to authorize the end-to-end encrypted channel [%s].',
                        $channelName,
                    ));
                $responseChannel['jwk'] = $encrypter->channelJwk($channelName);
                $privateTopics[] = $this->channelTopic($channelName);
            } else if (Str\starts_with($channelName, 'presence-')) {
                $presenceGrants[] = new MercureGrant(
                    vec[MercureGrant::ACTION_SUBSCRIBE],
                    vec[$this->channelTopic($channelName)],
                    vec[$this->subscriptionPattern($channelName)],
                    dict[
                        'user_id' =>
                            $this->broadcastingIdentifier($channelUser),
                        'user_info' => $result,
                    ],
                );
            } else {
                $privateTopics[] = $this->channelTopic($channelName);
            }
            $whisperTopics[] = $this->whisperTopic($channelName);
            $responseChannels[] = $responseChannel;
        }

        $grants = $presenceGrants;
        if (!C\is_empty($privateTopics))
            $grants = Vec\concat(
                vec[new MercureGrant(
                    vec[MercureGrant::ACTION_SUBSCRIBE],
                    $privateTopics,
                )],
                $grants,
            );
        // Whispers are published privately, so their topics need
        // "subscribe" on top of "publish" to be both sendable and
        // receivable.
        if ($this->clientEvents && !C\is_empty($whisperTopics))
            $grants[] = new MercureGrant(
                vec[
                    MercureGrant::ACTION_SUBSCRIBE,
                    MercureGrant::ACTION_PUBLISH,
                ],
                $whisperTopics,
            );

        return (
            new JsonResponse(dict[
                'channel_names' => $responseChannels,
                'expires_in' => $this->expiration,
                'topic_prefix' => $this->topicPrefix,
                'client_events' => $this->clientEvents,
            ])
        )->cookie($this->makeAuthorizationCookie($request, $grants, $user));
    }

    // Return the valid authentication response: auth() builds it.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public async function validAuthenticationResponse(
        Request $_request,
        mixed $result,
    ): Awaitable<mixed> {
        return $result;
    }

    // Broadcast the given event.
    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        $channels = $this->formatChannels($channels);
        if (C\is_empty($channels)) return;

        $socket = $payload['socket'] ?? null;
        unset($payload['socket']);
        $socket = $socket is string ? $socket : null;

        $public = vec[];
        $guarded = vec[];
        $encrypted = vec[];
        foreach ($channels as $channel) {
            if (Str\starts_with($channel, 'private-encrypted-')) {
                if ($this->encrypter is null)
                    throw new BroadcastException(Str\format(
                        'Mercure broadcasting requires an "encryption_key" configuration value to broadcast on the end-to-end encrypted channel [%s].',
                        $channel,
                    ));
                $encrypted[] = $channel;
            } else if ($this->isGuardedChannel($channel)) {
                $guarded[] = $channel;
            } else {
                $public[] = $channel;
            }
        }

        try {
            if (!C\is_empty($public))
                await $this->hub->publish(new MercureUpdate(
                    Vec\map(
                        $public,
                        $channel ==> $this->channelTopic($channel),
                    ),
                    $this->updateData($public, $event, $payload, $socket),
                    false,
                ));
            foreach ($guarded as $channel)
                await $this->hub->publish(new MercureUpdate(
                    vec[$this->channelTopic($channel)],
                    $this->updateData(vec[$channel], $event, $payload, $socket),
                    true,
                ));
            $encrypter = $this->encrypter;
            if ($encrypter is nonnull && !C\is_empty($encrypted)) {
                $plaintext = $this->updateData(null, $event, $payload, $socket);
                foreach ($encrypted as $channel)
                    await $this->hub->publish(new MercureUpdate(
                        vec[$this->channelTopic($channel)],
                        \json_encode(dict[
                            'channels' => vec[$channel],
                            'data' => $encrypter->encrypt($plaintext, $channel),
                        ]) as string,
                        true,
                    ));
            }
        } catch (\RuntimeException $e) {
            // The hub's exceptions chain the transport's cause.
            $previous = $e is MercureException ? $e->getPrevious() : null;
            throw new BroadcastException(
                'Mercure error: '.($previous ?? $e)->getMessage().'.',
                0,
                $e,
            );
        }
    }

    // Get the Mercure hub instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getHub(): MercureHub {
        return $this->hub;
    }

    // Set the Mercure hub instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function setHub(MercureHub $hub): void {
        $this->hub = $hub;
        $this->exemptCookieFromEncryption();
    }

    // Exempt the hub's cookie from encryption, since the hub reads it.
    protected function exemptCookieFromEncryption(): void {
        \Illuminate\Cookie\Middleware\EncryptCookies::except(
            $this->hub->getCookieName(),
        );
    }

    // Get the JSON envelope of an update: the channels, the event, the
    // payload and the socket, without the null ones.
    protected function updateData(
        ?vec<string> $channels,
        string $event,
        dict<string, mixed> $payload,
        ?string $socket,
    ): string {
        $data = dict[];
        if ($channels is nonnull) $data['channels'] = $channels;
        $data['event'] = $event;
        $data['payload'] = $payload;
        if ($socket is nonnull) $data['socket'] = $socket;
        return \json_encode($data) as string;
    }

    // Make the cookie that authorizes the subscriber for the grants.
    protected function makeAuthorizationCookie(
        Request $request,
        vec<MercureGrant> $grants,
        ?nonnull $user = null,
    ): \HackCompat\Http\Cookie {
        $claims = dict[];
        $user ??= $request->user<nonnull>();
        if ($user is nonnull)
            $claims['sub'] = $this->broadcastingIdentifier($user);
        try {
            return (new MercureAuthorization($this->hub, $this->expiration))
                ->createCookie($request, $grants, $claims);
        } catch (\RuntimeException $e) {
            throw new BroadcastException(
                Str\format(
                    'Mercure error: %s. Adjust the Mercure "public_url" configuration value so the hub [%s] shares a registrable domain with the application host [%s].',
                    Str\trim_right($e->getMessage(), '.'),
                    $this->hub->getPublicUrl(),
                    $request->host(),
                ),
                0,
                $e,
            );
        }
    }

    // Get the broadcasting identifier for the given user.
    protected function broadcastingIdentifier(nonnull $user): string {
        return self::broadcastIdentifier($user);
    }

    // Get the Mercure topic for the given channel.
    protected function channelTopic(string $channelName): string {
        return $this->topicPrefix.'channel/'.\rawurlencode($channelName);
    }

    // Get the Mercure topic client events are whispered on.
    protected function whisperTopic(string $channelName): string {
        return $this->topicPrefix.'whisper/'.\rawurlencode($channelName);
    }

    // Get the URL pattern of the hub's subscription events for the channel.
    protected function subscriptionPattern(string $channelName): string {
        $path = \parse_url($this->hub->getPublicUrl(), \PHP_URL_PATH);
        return (
            $path is string && $path !== '' ? $path : '/.well-known/mercure'
        ).
            '/subscriptions/:match_type/'.
            \rawurlencode($this->channelTopic($channelName)).
            '{/:subscriber}?';
    }
}
