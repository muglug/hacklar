namespace Laravel\Slack;

use type HackCompat\Notifications\NotifiableEntity;
use type Illuminate\Notifications\Notification;

/**
 * The "slack" notification channel: posts the notification's toSlack()
 * message through a Bot. The route is the notifiable's slackRoute() when it
 * is a Slack Notifiable, or its routeNotificationFor('slack') value: a
 * Route, a channel ID or an incoming webhook URL.
 */
final class SlackChannel
    implements \HackCompat\Notifications\NotificationChannel {
    public function __construct(private \Laravel\Slack\Bot $bot) {}

    public async function send(
        NotifiableEntity $notifiable,
        Notification $notification,
    ): Awaitable<mixed> {
        if (!($notification is SlackNotification))
            throw new \RuntimeException(
                'Notification is missing toSlack method.',
            );
        $route = $notifiable is Notifiable
            ? $notifiable->slackRoute()
            : self::route(
                $notifiable->routeNotificationFor('slack', $notification),
            );
        if ($route is null) return null;
        await $this->bot->post($route, $notification->toSlack($notifiable));
        return null;
    }

    // Posts a subject and text to a channel ID or incoming webhook URL.
    public function sendText(
        string $to,
        string $subject,
        string $text,
    ): Awaitable<void> {
        return $this->bot->post(
            self::route($to) as nonnull,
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

    private static function route(mixed $route): ?\Laravel\Slack\Route {
        if ($route is \Laravel\Slack\Route) return $route;
        if (!($route is string) || $route === '') return null;
        return \HH\Lib\Str\starts_with($route, 'https://')
            ? \Laravel\Slack\Route::webhook($route)
            : \Laravel\Slack\Route::channel($route);
    }
}
