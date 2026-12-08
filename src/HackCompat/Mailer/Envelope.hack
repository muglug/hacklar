namespace HackCompat\Mailer;

use namespace HH\Lib\{C, Dict, Vec};
use type HackCompat\Mime\{Address, Email};

/**
 * Symfony Mailer's Envelope: the SMTP sender and recipients, which may
 * differ from the message headers. create() takes the Return-Path, Sender
 * or first From address as the sender and To, Cc and Bcc as recipients.
 */
final class Envelope {
    private Address $sender;
    private vec<Address> $recipients = vec[];

    public function __construct(Address $sender, vec<Address> $recipients) {
        $this->sender = $sender;
        $this->setRecipients($recipients);
    }

    public static function create(Email $message): Envelope {
        $sender = $message->getReturnPath() ??
            $message->getSender() ??
            C\first($message->getFrom());
        if ($sender is null) {
            throw new \LogicException(
                'Unable to determine the sender of the message.',
            );
        }
        $recipients = Vec\concat(
            $message->getTo(),
            $message->getCc(),
            $message->getBcc(),
        );
        // Symfony keeps one entry per address.
        $unique = Dict\from_values($recipients, $a ==> $a->getAddress());
        return new Envelope(
            new Address($sender->getAddress(), $sender->getName()),
            vec($unique),
        );
    }

    public function getSender(): Address {
        return $this->sender;
    }

    public function setRecipients(vec<Address> $recipients): void {
        if (C\is_empty($recipients)) {
            throw new \InvalidArgumentException(
                'An envelope must have at least one recipient.',
            );
        }
        $this->recipients = $recipients;
    }

    public function getRecipients(): vec<Address> {
        return $this->recipients;
    }
}
