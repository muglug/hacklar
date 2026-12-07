namespace Laravel\Slack;

// Slack mrkdwn that is sent as written. Build it from trusted text with md(),
// or from user text with escape(), markdownf(), mention(), link() and date().
final class Markdown implements \Laravel\Slack\ContextElement {
    public function __construct(public string $text) {}

    public function isEmpty(): bool {
        return $this->text === '';
    }

    public function contextElement(): dict<string, mixed> {
        return \Laravel\Slack\_Private\mrkdwn($this);
    }
}
