namespace Laravel\Slack;

use namespace HH\Lib\Vec;
final class Context implements \Laravel\Slack\Block {
    public function __construct(
        public vec<\Laravel\Slack\ContextElement> $elements,
    ) {}
    public function kind(): string {
        return 'context';
    }
    public function wire(): dict<string, mixed> {
        return dict[
            'type' => 'context',
            'elements' => Vec\map($this->elements, $e ==> $e->contextElement()),
        ];
    }
}
