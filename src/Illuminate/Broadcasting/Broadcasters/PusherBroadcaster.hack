namespace Illuminate\Broadcasting\Broadcasters;

use namespace HH\Lib\{C, Regex, Str};
final class PusherBroadcaster {
    public function __construct(
        private \Hacklar\HttpClient $http,
        private string $endpoint,
        private string $appId,
        private string $key,
        private string $secret,
    ) {
        invariant(
            Regex\matches($appId, re'/^[A-Za-z0-9_-]+$/D') &&
                Regex\matches($key, re'/^[A-Za-z0-9_-]+$/D') &&
                $secret !== '',
            'Configure broadcast application credentials',
        );
    }
    private function signature(string $text): string {
        return \hash_hmac('sha256', $text, $this->secret) as string;
    }
    public static function validChannel(string $name): bool {
        return Regex\matches($name, re'/^[A-Za-z0-9_=@,.;-]{1,164}$/D');
    }
    private static function channel(string $channel): void {
        if (!self::validChannel($channel))
            throw new \Hacklar\HttpError(422, 'Invalid channel name');
    }
    public static function validSocket(string $id): bool {
        return Regex\matches($id, re'/^[0-9]+\.[0-9]+$/D');
    }
    private static function socket(string $id): void {
        if (!self::validSocket($id))
            throw new \Hacklar\HttpError(422, 'Invalid socket id');
    }
    // Call after checking the subscription policy. Presence identity is supplied
    // by the application from the authenticated session.
    public function authorize(
        string $socket,
        string $channel,
        ?string $member = null,
        dict<string, string> $info = dict[],
    ): dict<string, string> {
        self::socket($socket);
        self::channel($channel);
        $text = $socket.':'.$channel;
        $data = dict[];
        if (Str\starts_with($channel, 'presence-')) {
            invariant(
                $member is nonnull && $member !== '',
                'Presence requires a member id',
            );
            $json = \json_encode(
                dict['user_id' => $member, 'user_info' => $info],
            ) as string;
            $text .= ':'.$json;
            $data['channel_data'] = $json;
        } else if (!Str\starts_with($channel, 'private-'))
            throw new \Hacklar\HttpError(
                422,
                'Expected a private or presence channel',
            );
        $data['auth'] = $this->key.':'.$this->signature($text);
        return $data;
    }
    public async function broadcast(
        vec<string> $channels,
        string $event,
        mixed $payload,
        ?string $except = null,
    ): Awaitable<void> {
        invariant(
            !C\is_empty($channels) && C\count($channels) <= 100,
            'Invalid channel count',
        );
        foreach ($channels as $channel)
            self::channel($channel);
        invariant(
            $event !== '' && Str\length($event) <= 200,
            'Invalid event name',
        );
        $message = dict[
            'name' => $event,
            'channels' => $channels,
            'data' => \json_encode($payload) as string,
        ];
        if ($except is nonnull) {
            self::socket($except);
            $message['socket_id'] = $except;
        }
        $body = \json_encode($message) as string;
        $path = '/apps/'.$this->appId.'/events';
        $query = 'auth_key='.
            $this->key.
            '&auth_timestamp='.
            (string)\time().
            '&auth_version=1.0&body_md5='.
            \md5($body);
        $url = Str\trim_right($this->endpoint, '/').
            $path.
            '?'.
            $query.
            '&auth_signature='.
            $this->signature("POST\n".$path."\n".$query);
        $reply = await $this->http->request(
            'POST',
            $url,
            dict['Content-Type' => 'application/json'],
            $body,
        );
        if ($reply['status'] < 200 || $reply['status'] >= 300)
            throw new \Hacklar\BroadcastRejected($reply['status']);
    }
}
