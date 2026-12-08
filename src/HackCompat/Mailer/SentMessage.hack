namespace HackCompat\Mailer;

use namespace HH\Lib\Str;
use type HackCompat\Mime\{Email, Header\IdentificationHeader};

/**
 * Symfony Mailer's SentMessage: the message a transport accepted, with
 * its envelope and the rendered MIME text. The original message is cloned
 * and given a Message-ID first, so the raw text and the ID stay fixed.
 */
final class SentMessage {
    private Email $original;
    private string $raw;
    private string $messageId;

    public function __construct(Email $message, private Envelope $envelope) {
        $message->ensureValidity();
        $this->original = $message;
        $prepared = clone $message;
        $headers = $prepared->getHeaders();
        if (!$headers->has('Message-ID'))
            $headers->addIdHeader('Message-ID', $prepared->generateMessageId());
        $id = $headers->get('Message-ID');
        $this->messageId = $id is IdentificationHeader
            ? $id->getId()
            : Str\trim($id?->getBodyAsString() ?? '', '<>');
        $this->raw = $prepared->toString();
    }

    public function getOriginalMessage(): Email {
        return $this->original;
    }

    public function getEnvelope(): Envelope {
        return $this->envelope;
    }

    public function setMessageId(string $id): void {
        $this->messageId = $id;
    }

    public function getMessageId(): string {
        return $this->messageId;
    }

    public function toString(): string {
        return $this->raw;
    }
}
