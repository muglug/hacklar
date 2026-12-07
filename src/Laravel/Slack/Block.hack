namespace Laravel\Slack;

// A Block Kit layout block.
interface Block {
    public function kind(): string;
    public function wire(): dict<string, mixed>;
}
