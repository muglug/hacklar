namespace Laravel\Slack;

// A block written as Block Kit JSON, for blocks this package doesn't model.
// It isn't validated.
final class JSONBlock implements \Laravel\Slack\Block {
    public function __construct(public dict<string, mixed> $data) {}
    public function kind(): string {
        return 'JSON';
    }
    public function wire(): dict<string, mixed> {
        return $this->data;
    }
}
