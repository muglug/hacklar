namespace HackCompat\Mailer\Transport;

use type HackCompat\Mailer\{Envelope, SentMessage};
use type HackCompat\Mime\Email;

/**
 * Symfony Mailer's TransportInterface. Sending is asynchronous; a null
 * result means the transport chose not to send.
 */
interface TransportInterface {
    public function send(
        Email $message,
        ?Envelope $envelope = null,
    ): Awaitable<?SentMessage>;

    public function __toString(): string;
}
