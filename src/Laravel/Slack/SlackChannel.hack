namespace Laravel\Slack;

// Sends notifications through a Bot. Implements the string-addressed
// notification channel, where the address is a channel ID or an incoming
// webhook URL.
final class SlackChannel implements \Hacklar\NotificationChannel {
    public function __construct(private \Laravel\Slack\Bot $bot) {}

    public function send(
        string $to,
        string $subject,
        string $text,
    ): Awaitable<void> {
        $route = \HH\Lib\Str\starts_with($to, 'https://')
            ? \Laravel\Slack\Route::webhook($to)
            : \Laravel\Slack\Route::channel($to);
        return $this->bot->post(
            $route,
            new \Laravel\Slack\Message(
                \Laravel\Slack\markdownf("*%s*\n%s", $subject, $text),
            ),
        );
    }

    public function notify(
        \Laravel\Slack\Notifiable $notifiable,
        \Laravel\Slack\Message $message,
    ): Awaitable<void> {
        return $this->bot->post($notifiable->slackRoute(), $message);
    }
}
