namespace Laravel\Slack;

final class Field {
    public function __construct(
        public \Laravel\Slack\Markdown $label,
        public \Laravel\Slack\Markdown $value,
    ) {}
    public function markdown(): \Laravel\Slack\Markdown {
        return new \Laravel\Slack\Markdown(
            '*'.$this->label->text."*\n".$this->value->text,
        );
    }
}
