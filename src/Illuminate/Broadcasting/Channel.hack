namespace Illuminate\Broadcasting;

use type Illuminate\Contracts\Broadcasting\HasBroadcastChannel;

// A channel name, or an entity that names its own broadcast channel.
case type ChannelName = string | HasBroadcastChannel;

/* HAKANA_IGNORE[MissingFinalOrAbstract] Laravel's channel types extend it. */
class Channel {
    // The channel's name.
    public string $name;

    // Create a new channel instance.
    public function __construct(ChannelName $name) {
        $this->name = self::nameOf($name);
    }

    // Convert the channel instance to a string.
    public function __toString(): string {
        return $this->name;
    }

    protected static function nameOf(ChannelName $name): string {
        return $name is HasBroadcastChannel ? $name->broadcastChannel() : $name;
    }
}
