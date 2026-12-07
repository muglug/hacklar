namespace Laravel\Slack;

// An overflow menu of up to five options.
final class Overflow implements \Laravel\Slack\Element {
    public function __construct(public vec<\Laravel\Slack\Option> $options) {}
    public function element(): dict<string, mixed> {
        return \Laravel\Slack\Select::choices('overflow', '', $this->options);
    }
}
