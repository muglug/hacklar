namespace Laravel\Slack;

use namespace Laravel\Slack\_Private;
// An image block, or an image inside a section or context block. Only image
// blocks may have a title.
final class Image
    implements
        \Laravel\Slack\Block,
        \Laravel\Slack\Element,
        \Laravel\Slack\ContextElement {
    public function __construct(
        public string $url,
        public string $altText,
        public string $title = '',
    ) {}
    public function kind(): string {
        return 'image';
    }
    public function wire(): dict<string, mixed> {
        $image = dict[
            'type' => 'image',
            'image_url' => $this->url,
            'alt_text' => $this->altText,
        ];
        if ($this->title !== '') $image['title'] = _Private\plain($this->title);
        return $image;
    }
    public function element(): dict<string, mixed> {
        return $this->wire();
    }
    public function contextElement(): dict<string, mixed> {
        return $this->wire();
    }
}
