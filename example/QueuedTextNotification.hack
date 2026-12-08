namespace App;

use namespace HH\Lib\Vec;

// A TextNotification sent from the queue, one job per channel.
final class QueuedTextNotification
    extends TextNotification
    implements \Illuminate\Contracts\Queue\ShouldQueue {
    // Register the notification with the queued notification registry.
    public static function register(
        \HackCompat\Notifications\QueuedNotifications $registry,
    ): void {
        $registry->notification<QueuedTextNotification>(
            $notification ==> $notification->toQueued(),
            $data ==> {
                $fields = \Hacklar\QueuedCommand::stringKeyed($data);
                return new QueuedTextNotification(
                    Vec\map(
                        ($fields['channels'] ?? vec[]) as vec<_>,
                        $channel ==> $channel as string,
                    ),
                    ($fields['subject'] ?? null) as string,
                    ($fields['text'] ?? null) as string,
                );
            },
        );
    }
}
