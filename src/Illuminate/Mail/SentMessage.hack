namespace Illuminate\Mail;

use type HackCompat\Mailer\{Envelope, SentMessage as SymfonySentMessage};
use type HackCompat\Mime\Email;

/**
 * Laravel's sent message forwards calls to the Symfony sent message
 * through __call; the forwarded methods are written out here. Laravel's
 * __serialize hooks are not needed: queued mail does not carry it.
 */
final class SentMessage {
    // Create a new SentMessage instance.
    public function __construct(protected SymfonySentMessage $sentMessage) {}

    // Get the underlying Symfony Mailer SentMessage instance.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function getSymfonySentMessage(): SymfonySentMessage {
        return $this->sentMessage;
    }

    public function getMessageId(): string {
        return $this->sentMessage->getMessageId();
    }

    public function getOriginalMessage(): Email {
        return $this->sentMessage->getOriginalMessage();
    }

    public function getEnvelope(): Envelope {
        return $this->sentMessage->getEnvelope();
    }

    public function toString(): string {
        return $this->sentMessage->toString();
    }
}
