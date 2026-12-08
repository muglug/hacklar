namespace Illuminate\Broadcasting;

final class PresenceChannel extends Channel {
    // Create a new channel instance.
    public function __construct(string $name) {
        parent::__construct('presence-'.$name);
    }
}
