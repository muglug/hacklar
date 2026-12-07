namespace Laravel\Slack;

// A menu choice that runs its action when picked.
final class Option {
    public function __construct(
        public string $label,
        public \Laravel\Slack\Action $action,
    ) {}
}
