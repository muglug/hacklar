namespace Illuminate\Mail\Transport;

use type HackCompat\Mailer\{Envelope, SentMessage};
use type HackCompat\Mailer\Transport\TransportInterface;
use type HackCompat\Mime\Email;
use type Illuminate\Support\Collection;

final class ArrayTransport implements TransportInterface {
    // The collection of Symfony Messages.
    protected Collection<int, SentMessage> $messages;

    // Create a new array transport instance.
    public function __construct() {
        $this->messages = new Collection(vec[]);
    }

    public async function send(
        Email $message,
        ?Envelope $envelope = null,
    ): Awaitable<?SentMessage> {
        $sent =
            new SentMessage($message, $envelope ?? Envelope::create($message));
        $this->messages->push($sent);
        return $sent;
    }

    // Retrieve the collection of messages.
    public function messages(): Collection<int, SentMessage> {
        return $this->messages;
    }

    // Clear all of the messages from the local collection.
    public function flush(): Collection<int, SentMessage> {
        $this->messages = new Collection(vec[]);
        return $this->messages;
    }

    public function __toString(): string {
        return 'array';
    }
}
