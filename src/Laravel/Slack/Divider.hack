namespace Laravel\Slack;

final class Divider implements \Laravel\Slack\Block {
    public function kind(): string {
        return 'divider';
    }
    public function wire(): dict<string, mixed> {
        return dict['type' => 'divider'];
    }
}
