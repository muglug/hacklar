namespace Laravel\Slack;

use namespace Laravel\Slack\_Private;
// Who used a button or menu, and where. Reply, Update and Delete answer
// through the interaction's response URL: Slack accepts up to five answers in
// the 30 minutes after the interaction.
final class Interaction {
    public function __construct(
        public string $userId,
        public string $teamId,
        public string $channelId,
        public string $messageTs,
        public string $selectedUser = '',
        public string $selectedConversation = '',
        private string $responseUrl = '',
        private ?\Laravel\Slack\Bot $bot = null,
    ) {}

    // Posts a message only the interacting user sees.
    public function reply(\Laravel\Slack\Message $message): Awaitable<void> {
        return $this->respond(
            \Laravel\Slack\Response::REPLIED,
            $message,
            'ephemeral',
            false,
        );
    }

    // Replaces the message that holds the element.
    public function update(\Laravel\Slack\Message $message): Awaitable<void> {
        return $this->respond(
            \Laravel\Slack\Response::UPDATED,
            $message,
            '',
            true,
        );
    }

    // Deletes the message that holds the element.
    public async function delete(): Awaitable<void> {
        $bot = $this->bot();
        if (
            $bot->record(shape(
                'route' => new \Laravel\Slack\Route($this->channelId),
                'message' => new \Laravel\Slack\Message(\Laravel\Slack\md('')),
                'response' => \Laravel\Slack\Response::DELETED,
            ))
        ) return;
        await $bot->respond($this->responseUrl, '{"delete_original":true}');
    }

    private async function respond(
        \Laravel\Slack\Response $kind,
        \Laravel\Slack\Message $message,
        string $responseType,
        bool $replaceOriginal,
    ): Awaitable<void> {
        $message->validate();
        $bot = $this->bot();
        if (
            $bot->record(shape(
                'route' => new \Laravel\Slack\Route($this->channelId),
                'message' => $message,
                'response' => $kind,
            ))
        ) return;
        $wire = $message->wire($responseType, $replaceOriginal);
        await $bot->respond($this->responseUrl, _Private\json($wire));
    }

    private function bot(): \Laravel\Slack\Bot {
        $bot = $this->bot;
        invariant(
            $bot is nonnull,
            'slack: the interaction was not created by a Bot',
        );
        return $bot;
    }

    public function toStored(): dict<string, mixed> {
        $stored = dict[
            'user_id' => $this->userId,
            'channel_id' => $this->channelId,
            'message_ts' => $this->messageTs,
        ];
        if ($this->teamId !== '') $stored['team_id'] = $this->teamId;
        if ($this->selectedUser !== '')
            $stored['selected_user'] = $this->selectedUser;
        if ($this->selectedConversation !== '')
            $stored['selected_conversation'] = $this->selectedConversation;
        return $stored;
    }
}
