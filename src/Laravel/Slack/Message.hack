namespace Laravel\Slack;

use namespace HH\Lib\{C, Vec};
use namespace Laravel\Slack\_Private;
// A Slack message. Text is required: it is the notification text and the
// fallback for clients that can't show blocks.
final class Message {
    public string $thread = '';
    public bool $replyBroadcast = false;
    public string $username = '';
    public string $iconEmoji = '';
    public string $iconUrl = '';
    public bool $hideLinkPreviews = false;
    public bool $hideMediaPreviews = false;

    public function __construct(
        public \Laravel\Slack\Markdown $text,
        public vec<\Laravel\Slack\Block> $blocks = vec[],
    ) {}

    public function withBlocks(\Laravel\Slack\Block ...$blocks): this {
        $next = clone $this;
        $next->blocks = vec($blocks);
        return $next;
    }

    // Replies in the thread of the message with this timestamp. Broadcast
    // also shows the reply in the channel.
    public function inThread(string $ts, bool $broadcast = false): this {
        $next = clone $this;
        $next->thread = $ts;
        $next->replyBroadcast = $broadcast;
        return $next;
    }

    // Overrides the bot's name and icon, when the app has chat:write.customize.
    public function postedAs(
        string $username,
        string $iconEmoji = '',
        string $iconUrl = '',
    ): this {
        $next = clone $this;
        $next->username = $username;
        $next->iconEmoji = $iconEmoji;
        $next->iconUrl = $iconUrl;
        return $next;
    }

    public function withoutLinkPreviews(): this {
        $next = clone $this;
        $next->hideLinkPreviews = true;
        return $next;
    }

    public function withoutMediaPreviews(): this {
        $next = clone $this;
        $next->hideMediaPreviews = true;
        return $next;
    }

    // Checks the message against Slack's limits, so a bad message fails where
    // it is built instead of at Slack.
    public function validate(): void {
        $problems =
            (new \Laravel\Slack\_Private\MessageCheck())->message($this);
        if (!C\is_empty($problems))
            throw new \Laravel\Slack\InvalidMessageException($problems);
    }

    public function wire(
        string $responseType = '',
        ?bool $replaceOriginal = null,
        string $channel = '',
    ): dict<string, mixed> {
        $wire = dict[];
        if ($channel !== '') $wire['channel'] = $channel;
        if ($responseType !== '') $wire['response_type'] = $responseType;
        if ($replaceOriginal is nonnull)
            $wire['replace_original'] = $replaceOriginal;
        $wire['text'] = $this->text->text;
        if (!C\is_empty($this->blocks))
            $wire['blocks'] = Vec\map($this->blocks, $block ==> $block->wire());
        if ($this->thread !== '') $wire['thread_ts'] = $this->thread;
        if ($this->replyBroadcast) $wire['reply_broadcast'] = true;
        if ($this->username !== '') $wire['username'] = $this->username;
        if ($this->iconEmoji !== '') $wire['icon_emoji'] = $this->iconEmoji;
        if ($this->iconUrl !== '') $wire['icon_url'] = $this->iconUrl;
        if ($this->hideLinkPreviews) $wire['unfurl_links'] = false;
        if ($this->hideMediaPreviews) $wire['unfurl_media'] = false;
        return $wire;
    }

    public function toJson(): string {
        return _Private\json($this->wire());
    }

    // Reads a message written by toJson. Its blocks come back as JSONBlocks.
    public static function fromJson(string $json): \Laravel\Slack\Message {
        $data = _Private\decode($json);
        invariant(
            $data is dict<_, _>,
            "slack: the message JSON doesn't decode",
        );
        $text = $data['text'] ?? '';
        $message = new \Laravel\Slack\Message(
            new \Laravel\Slack\Markdown($text is string ? $text : ''),
        );
        $blocks = $data['blocks'] ?? vec[];
        if ($blocks is vec<_>)
            foreach ($blocks as $block) {
                if ($block is dict<_, _>) {
                    $fields = dict[];
                    foreach ($block as $key => $value)
                        $fields[(string)$key] = $value;
                    $message->blocks[] = new \Laravel\Slack\JSONBlock($fields);
                }
            }
        $string = (string $key) ==> {
            $value = $data[$key] ?? '';
            return $value is string ? $value : '';
        };
        $message->thread = $string('thread_ts');
        $message->replyBroadcast = ($data['reply_broadcast'] ?? false) === true;
        $message->username = $string('username');
        $message->iconEmoji = $string('icon_emoji');
        $message->iconUrl = $string('icon_url');
        $message->hideLinkPreviews = ($data['unfurl_links'] ?? null) === false;
        $message->hideMediaPreviews = ($data['unfurl_media'] ?? null) === false;
        return $message;
    }

    // A Block Kit Builder link that previews the message's blocks.
    public function builderUrl(): string {
        $preview = _Private\json(dict[
            'blocks' => Vec\map($this->blocks, $block ==> $block->wire()),
        ]);
        return
            'https://app.slack.com/block-kit-builder#'.\rawurlencode($preview);
    }
}
