namespace Laravel\Slack;

// A menu of conversations. The picked one is the interaction's
// selectedConversation.
final class ConversationsSelect implements \Laravel\Slack\Element {
    public function __construct(
        public \Laravel\Slack\Action $action,
        public string $placeholder = '',
    ) {}
    public function element(): dict<string, mixed> {
        return \Laravel\Slack\UsersSelect::picker(
            'conversations_select',
            $this->placeholder,
            $this->action,
        );
    }
}
