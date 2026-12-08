namespace Illuminate\Mail\Events;

final class MessageSending {
    // Create a new event instance.
    public function __construct(
        public \HackCompat\Mime\Email $message,
        public dict<string, mixed> $data = dict[],
    ) {}
}
