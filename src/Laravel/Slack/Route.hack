namespace Laravel\Slack;

// Where a message goes: a channel (posted with the route's token or the bot
// token), or an incoming webhook URL. Give it one of the two.
final class Route {
    public function __construct(
        public string $channel = '',
        public string $token = '',
        public string $webhook = '',
    ) {}

    public static function channel(string $channel, string $token = ''): this {
        return new static($channel, $token);
    }

    public static function webhook(string $url): this {
        return new static('', '', $url);
    }

    // Describes the route with its token and webhook URL redacted.
    public function toString(): string {
        if ($this->webhook !== '') return 'webhook [redacted]';
        if ($this->token !== '')
            return $this->channel.' with token [redacted]';
        return $this->channel;
    }
}
