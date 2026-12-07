namespace Laravel\Slack;

use namespace Laravel\Slack\_Private;
// A confirmation dialog. Empty labels default to "Are you sure?", "Confirm"
// and "Cancel".
final class Confirm {
    public function __construct(
        public string $text,
        public string $title = '',
        public string $confirm = '',
        public string $deny = '',
    ) {}
    public function labels(): (string, string, string) {
        return tuple(
            $this->title === '' ? 'Are you sure?' : $this->title,
            $this->confirm === '' ? 'Confirm' : $this->confirm,
            $this->deny === '' ? 'Cancel' : $this->deny,
        );
    }
    public function wire(): dict<string, mixed> {
        list($title, $confirm, $deny) = $this->labels();
        return dict[
            'title' => _Private\plain($title),
            'text' => _Private\plain($this->text),
            'confirm' => _Private\plain($confirm),
            'deny' => _Private\plain($deny),
        ];
    }
}
