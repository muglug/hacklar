namespace Illuminate\Broadcasting\Broadcasters;

use namespace HH\Lib\Str;

trait UsePusherChannelConventions {
    // Return true if the channel is protected by authentication.
    public function isGuardedChannel(string $channel): bool {
        return Str\starts_with($channel, 'private-') ||
            Str\starts_with($channel, 'presence-');
    }

    // Remove prefix from channel name.
    public function normalizeChannelName(string $channel): string {
        foreach (
            vec['private-encrypted-', 'private-', 'presence-'] as $prefix
        ) {
            if (Str\starts_with($channel, $prefix))
                return Str\strip_prefix($channel, $prefix);
        }
        return $channel;
    }
}
