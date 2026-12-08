namespace Illuminate\Broadcasting;

final class PrivateChannel extends Channel {
    // Create a new channel instance.
    public function __construct(ChannelName $name) {
        parent::__construct('private-'.self::nameOf($name));
    }
}
