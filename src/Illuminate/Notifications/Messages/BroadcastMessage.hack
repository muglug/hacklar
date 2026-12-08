namespace Illuminate\Notifications\Messages;

final class BroadcastMessage {
    use \Illuminate\Bus\Queueable;

    // Create a new message instance.
    public function __construct(public dict<string, mixed> $data) {}

    // Set the message data.
    public function data(dict<string, mixed> $data): this {
        $this->data = $data;
        return $this;
    }
}
