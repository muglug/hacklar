namespace Laravel\Slack;

use namespace HH\Lib\{C, Vec};
use namespace Laravel\Slack\_Private;
final class Section implements \Laravel\Slack\Block {
    public function __construct(
        public ?\Laravel\Slack\Markdown $text = null,
        public vec<\Laravel\Slack\Field> $fields = vec[],
        public ?\Laravel\Slack\Element $accessory = null,
    ) {}
    public function kind(): string {
        return 'section';
    }
    public function wire(): dict<string, mixed> {
        $section = dict['type' => 'section'];
        $text = $this->text;
        if ($text is nonnull && !$text->isEmpty())
            $section['text'] = _Private\mrkdwn($text);
        if (!C\is_empty($this->fields))
            $section['fields'] =
                Vec\map($this->fields, $f ==> _Private\mrkdwn($f->markdown()));
        if ($this->accessory is nonnull)
            $section['accessory'] = $this->accessory->element();
        return $section;
    }
}
