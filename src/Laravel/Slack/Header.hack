namespace Laravel\Slack;

use namespace Laravel\Slack\_Private;
final class Header implements \Laravel\Slack\Block {
    public function __construct(public string $text) {}
    public function kind(): string {
        return 'header';
    }
    public function wire(): dict<string, mixed> {
        return dict['type' => 'header', 'text' => _Private\plain($this->text)];
    }
}
