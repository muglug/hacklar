namespace Illuminate\Mail\Events;

/**
 * Laravel reads $event->message through __get; here it is a property set
 * from the sent message. The serialization hooks are not needed.
 */
final class MessageSent {
    public \HackCompat\Mime\Email $message;

    // Create a new event instance.
    public function __construct(
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Read by event listeners, as in Laravel. */
        public \Illuminate\Mail\SentMessage $sent,
        /* HAKANA_IGNORE[UnusedPublicOrProtectedProperty] Read by event listeners, as in Laravel. */
        public dict<string, mixed> $data = dict[],
    ) {
        $this->message = $sent->getOriginalMessage();
    }
}
