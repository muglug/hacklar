namespace HackCompat\Broadcasting;

use namespace HH\Lib\{C, Regex, Str};

// The Pusher client's options: the HTTP API origin (scheme, host and port,
// or a Pusher cluster) and the path prefix.
type PusherOptions = shape(
    ?'host' => string,
    ?'port' => int,
    ?'scheme' => string,
    ?'useTLS' => bool,
    ?'cluster' => string,
    ?'base_path' => string,
);

/**
 * The parts of the Pusher PHP SDK (pusher/pusher-php-server) that Laravel's
 * PusherBroadcaster uses, over the Pusher HTTP API: trigger() publishes
 * signed events, and authorizeChannel(), authorizePresenceChannel() and
 * authenticateUser() sign subscriptions. Reverb and Soketi speak the same
 * API. End-to-end encrypted channels (the SDK's encryption master key) are
 * not supported: private-encrypted- events are sent unencrypted.
 * [Pusher HTTP API](https://pusher.com/docs/channels/library_auth_reference/rest-api/)
 */
final class Pusher {
    public function __construct(
        private string $key,
        private string $secret,
        private string $appId,
        private PusherOptions $options = shape(),
        private ?\Hacklar\HttpClient $client = null,
    ) {
        invariant(
            Regex\matches($appId, re'/^[A-Za-z0-9_-]+$/D') &&
                Regex\matches($key, re'/^[A-Za-z0-9_-]+$/D') &&
                $secret !== '',
            'Configure broadcast application credentials',
        );
    }

    // The SDK's settings: the auth key and secret, and the API origin.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getSettings(): shape(
        'auth_key' => string,
        'secret' => string,
        'app_id' => string,
        'base_url' => string,
    ) {
        return shape(
            'auth_key' => $this->key,
            'secret' => $this->secret,
            'app_id' => $this->appId,
            'base_url' => $this->baseUrl(),
        );
    }

    public static function validChannel(string $name): bool {
        return Regex\matches($name, re'/^[A-Za-z0-9_=@,.;-]{1,164}$/D');
    }

    public static function validSocket(string $id): bool {
        return Regex\matches($id, re'/^[0-9]+\.[0-9]+$/D');
    }

    // Sign a private channel subscription; returns the JSON auth response.
    public function authorizeChannel(
        string $channel,
        string $socketId,
    ): string {
        self::checkChannel($channel);
        self::checkSocket($socketId);
        return \json_encode(dict[
            'auth' => $this->key.':'.$this->sign($socketId.':'.$channel),
        ]) as string;
    }

    // Sign a presence channel subscription with the member's ID and info.
    public function authorizePresenceChannel(
        string $channel,
        string $socketId,
        string $userId,
        mixed $userInfo = null,
    ): string {
        self::checkChannel($channel);
        self::checkSocket($socketId);
        $data = dict['user_id' => $userId];
        if ($userInfo is nonnull) $data['user_info'] = $userInfo;
        $channelData = \json_encode($data) as string;
        return \json_encode(dict[
            'auth' => $this->key.
                ':'.
                $this->sign($socketId.':'.$channel.':'.$channelData),
            'channel_data' => $channelData,
        ]) as string;
    }

    // Sign a user authentication (Pusher's signin).
    public function authenticateUser(
        string $socketId,
        mixed $userData,
    ): dict<string, string> {
        self::checkSocket($socketId);
        $encoded = \json_encode($userData) as string;
        return dict[
            'auth' => $this->key.':'.$this->sign($socketId.'::user::'.$encoded),
            'user_data' => $encoded,
        ];
    }

    /**
     * Publish an event on up to 100 channels. The data is JSON-encoded; a
     * socket_id parameter excludes that connection. Throws
     * PusherApiErrorException on a non-2xx reply.
     */
    public async function trigger(
        vec<string> $channels,
        string $event,
        mixed $data,
        dict<string, string> $params = dict[],
    ): Awaitable<void> {
        invariant(
            !C\is_empty($channels) && C\count($channels) <= 100,
            'Invalid channel count',
        );
        foreach ($channels as $channel)
            self::checkChannel($channel);
        invariant(
            $event !== '' && Str\length($event) <= 200,
            'Invalid event name',
        );
        $message = dict[
            'name' => $event,
            'channels' => $channels,
            'data' => $data is string ? $data : \json_encode($data) as string,
        ];
        $socket = $params['socket_id'] ?? null;
        if ($socket is nonnull) {
            self::checkSocket($socket);
            $message['socket_id'] = $socket;
        }
        $body = \json_encode($message) as string;
        $path = Str\trim_right($this->options['base_path'] ?? '', '/').
            '/apps/'.
            $this->appId.
            '/events';
        $query = 'auth_key='.
            $this->key.
            '&auth_timestamp='.
            (string)\time().
            '&auth_version=1.0&body_md5='.
            \md5($body);
        $url = $this->baseUrl().
            $path.
            '?'.
            $query.
            '&auth_signature='.
            $this->sign("POST\n".$path."\n".$query);
        $client = $this->client ?? new \Hacklar\CurlClient();
        $reply = await $client->request(
            'POST',
            $url,
            dict['Content-Type' => 'application/json'],
            $body,
        );
        if ($reply['status'] < 200 || $reply['status'] >= 300)
            throw new PusherApiErrorException(
                'Broadcast service returned HTTP '.(string)$reply['status'],
                $reply['status'],
            );
    }

    private function baseUrl(): string {
        $options = $this->options;
        $cluster = $options['cluster'] ?? null;
        $tls = $options['useTLS'] ?? null;
        $scheme = $options['scheme'] ??
            ($tls === false ? 'http' : ($tls === true ? 'https' : null)) ??
            ($cluster is nonnull ? 'https' : 'http');
        $host = $options['host'] ??
            ($cluster is nonnull ? 'api-'.$cluster.'.pusher.com' : '127.0.0.1');
        $port = $options['port'] ?? null;
        return $scheme.'://'.$host.($port is null ? '' : ':'.(string)$port);
    }

    private function sign(string $text): string {
        return \hash_hmac('sha256', $text, $this->secret) as string;
    }

    private static function checkChannel(string $channel): void {
        if (!self::validChannel($channel))
            throw new \Hacklar\HttpError(422, 'Invalid channel name');
    }

    private static function checkSocket(string $id): void {
        if (!self::validSocket($id))
            throw new \Hacklar\HttpError(422, 'Invalid socket id');
    }
}
