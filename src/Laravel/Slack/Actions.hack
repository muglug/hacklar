namespace Laravel\Slack;

use namespace HH\Lib\Vec;
final class Actions implements \Laravel\Slack\Block {
    public function __construct(public vec<\Laravel\Slack\Element> $elements) {}
    public function kind(): string {
        return 'actions';
    }
    public function wire(): dict<string, mixed> {
        return dict[
            'type' => 'actions',
            'elements' => Vec\map($this->elements, $e ==> $e->element()),
        ];
    }
}
