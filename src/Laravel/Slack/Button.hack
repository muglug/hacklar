namespace Laravel\Slack;

use namespace Laravel\Slack\_Private;
// A button that opens a URL or runs an action. Give it one of the two.
final class Button implements \Laravel\Slack\Element {
    public function __construct(
        public string $label,
        public string $url = '',
        public ?\Laravel\Slack\Action $action = null,
        public ?\Laravel\Slack\Style $style = null,
        public ?\Laravel\Slack\Confirm $confirm = null,
    ) {}
    public static function link(string $label, string $url): this {
        return new static($label, $url);
    }
    public static function run(
        string $label,
        \Laravel\Slack\Action $action,
    ): this {
        return new static($label, '', $action);
    }
    public function withStyle(\Laravel\Slack\Style $style): this {
        $next = clone $this;
        $next->style = $style;
        return $next;
    }
    public function withConfirm(\Laravel\Slack\Confirm $confirm): this {
        $next = clone $this;
        $next->confirm = $confirm;
        return $next;
    }
    public function element(): dict<string, mixed> {
        $button = dict[
            'type' => 'button',
            'text' => _Private\plain($this->label),
        ];
        if ($this->url !== '') $button['url'] = $this->url;
        $action = $this->action;
        if ($action is nonnull) {
            $encoded = \Laravel\Slack\Action::encode($action);
            $button['action_id'] = \Laravel\Slack\Action::id(
                $encoded['name'],
                'button',
                $encoded['json'],
            );
            $button['value'] = $encoded['json'];
        }
        if ($this->style is nonnull) $button['style'] = (string)$this->style;
        if ($this->confirm is nonnull)
            $button['confirm'] = $this->confirm->wire();
        return $button;
    }
}
