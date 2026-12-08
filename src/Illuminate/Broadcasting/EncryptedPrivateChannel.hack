namespace Illuminate\Broadcasting;

final class EncryptedPrivateChannel extends Channel {
    // Create a new channel instance.
    public function __construct(ChannelName $name) {
        parent::__construct('private-encrypted-'.self::nameOf($name));
    }
}
