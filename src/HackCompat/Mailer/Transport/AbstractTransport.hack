namespace HackCompat\Mailer\Transport;

use type HackCompat\Mailer\{Envelope, SentMessage};
use type HackCompat\Mime\Email;

// Symfony Mailer's AbstractTransport: builds the sent message and hands it
// to doSend().
abstract class AbstractTransport implements TransportInterface {
    public async function send(
        Email $message,
        ?Envelope $envelope = null,
    ): Awaitable<?SentMessage> {
        $sent =
            new SentMessage($message, $envelope ?? Envelope::create($message));
        await $this->doSend($sent);
        return $sent;
    }

    abstract protected function doSend(SentMessage $message): Awaitable<void>;

    abstract public function __toString(): string;
}
