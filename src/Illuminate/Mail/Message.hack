namespace Illuminate\Mail;

use namespace HH\Lib\{Regex, Str, Vec};
use type HackCompat\Mime\{Address, DataPart, Email, Headers};
use type Illuminate\Contracts\Mail\Attachable;

// Laravel's ['name' => ..., 'email' => ...] recipient array.
type RecipientShape = shape('email' => string, ?'name' => ?string);

// One recipient: an address string, an address object or a recipient array.
case type MailAddress = string | Address | Mailables\Address | RecipientShape;

/**
 * The recipients Laravel's mail methods take: one address, a list of them,
 * or an ['address' => 'name'] dict. Laravel also takes objects with email
 * and name properties, such as users; pass a Mailables\Address for those.
 */
// A list of recipients or an ['address' => 'name'] dict.
case type MailAddressList = vec<MailAddress> | dict<string, string>;

case type MailAddresses = string
    | Address
    | Mailables\Address
    | dict<string, string>
    | vec<MailAddress>;

/**
 * Laravel's message wraps a Symfony Email and forwards other calls to it
 * through __call; here the forwarded methods the mailer uses (html, text,
 * getHeaders) are written out, and getSymfonyMessage() reaches the rest.
 */
final class Message {

    // Create a new message instance.
    public function __construct(protected Email $message) {}

    // Add a "from" address to the message.
    public function from(MailAddresses $address, ?string $name = null): this {
        if ($address is vec<_> || $address is dict<_, _>)
            $this->message->from(...$this->addressList($address));
        else $this->message->from($this->createAddress($address, $name));
        return $this;
    }

    // Set the "sender" of the message.
    public function sender(MailAddress $address, ?string $name = null): this {
        $this->message->sender($this->createAddress($address, $name));
        return $this;
    }

    // Set the "return path" of the message.
    public function returnPath(string $address): this {
        $this->ensureAddressIsSafe($address);
        $this->message->returnPath($address);
        return $this;
    }

    // Add a recipient to the message.
    public function to(
        MailAddresses $address,
        ?string $name = null,
        bool $override = false,
    ): this {
        if ($override) {
            if ($address is vec<_> || $address is dict<_, _>)
                $this->message->to(...$this->addressList($address));
            else $this->message->to($this->createAddress($address, $name));
            return $this;
        }
        return $this->addAddresses($address, $name, 'To');
    }

    // Remove all "to" addresses from the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function forgetTo(): this {
        $to = $this->message->getTo();
        if ($to !== vec[]) {
            $this->addAddressDebugHeader('X-To', $to);
            $this->message->to();
        }
        return $this;
    }

    // Add a carbon copy to the message.
    public function cc(
        MailAddresses $address,
        ?string $name = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $override = false,
    ): this {
        if ($override) {
            if ($address is vec<_> || $address is dict<_, _>)
                $this->message->cc(...$this->addressList($address));
            else $this->message->cc($this->createAddress($address, $name));
            return $this;
        }
        return $this->addAddresses($address, $name, 'Cc');
    }

    // Remove all carbon copy addresses from the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function forgetCc(): this {
        $cc = $this->message->getCc();
        if ($cc !== vec[]) {
            $this->addAddressDebugHeader('X-Cc', $cc);
            $this->message->cc();
        }
        return $this;
    }

    // Add a blind carbon copy to the message.
    public function bcc(
        MailAddresses $address,
        ?string $name = null,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        bool $override = false,
    ): this {
        if ($override) {
            if ($address is vec<_> || $address is dict<_, _>)
                $this->message->bcc(...$this->addressList($address));
            else $this->message->bcc($this->createAddress($address, $name));
            return $this;
        }
        return $this->addAddresses($address, $name, 'Bcc');
    }

    // Remove all of the blind carbon copy addresses from the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function forgetBcc(): this {
        $bcc = $this->message->getBcc();
        if ($bcc !== vec[]) {
            $this->addAddressDebugHeader('X-Bcc', $bcc);
            $this->message->bcc();
        }
        return $this;
    }

    // Add a "reply to" address to the message.
    public function replyTo(
        MailAddresses $address,
        ?string $name = null,
    ): this {
        return $this->addAddresses($address, $name, 'ReplyTo');
    }

    // Add a recipient to the message: a list replaces the recipients of
    // that type, a single address is added to them, as in Laravel.
    protected function addAddresses(
        MailAddresses $address,
        ?string $name,
        string $type,
    ): this {
        if ($address is vec<_> || $address is dict<_, _>) {
            $addresses = $this->addressList($address);
            switch ($type) {
                case 'To':
                    $this->message->to(...$addresses);
                    break;
                case 'Cc':
                    $this->message->cc(...$addresses);
                    break;
                case 'Bcc':
                    $this->message->bcc(...$addresses);
                    break;
                default:
                    $this->message->replyTo(...$addresses);
            }
        } else {
            $created = $this->createAddress($address, $name);
            switch ($type) {
                case 'To':
                    $this->message->addTo($created);
                    break;
                case 'Cc':
                    $this->message->addCc($created);
                    break;
                case 'Bcc':
                    $this->message->addBcc($created);
                    break;
                default:
                    $this->message->addReplyTo($created);
            }
        }
        return $this;
    }

    private function addressList(MailAddressList $addresses): vec<Address> {
        if ($addresses is dict<_, _>) {
            $list = vec[];
            foreach ($addresses as $email => $name)
                $list[] = $this->createAddress($email, $name);
            return $list;
        }
        return Vec\map(
            $addresses,
            $address ==> $this->createAddress($address, null),
        );
    }

    // Create a new address instance.
    protected function createAddress(
        MailAddress $address,
        ?string $name = null,
    ): Address {
        if ($address is Address) {
            $this->ensureAddressIsSafe($address->getAddress());
            return $address;
        }
        if ($address is Mailables\Address)
            return $this->createAddress($address->address, $address->name);
        if ($address is string) {
            $this->ensureAddressIsSafe($address);
            return new Address($address, $name ?? '');
        }
        return
            $this->createAddress($address['email'], $address['name'] ?? null);
    }

    // Ensure that the given address does not contain line breaks.
    protected function ensureAddressIsSafe(string $address): void {
        if (Regex\matches($address, re'/[\r\n]/')) {
            throw new \InvalidArgumentException(
                'Email addresses may not contain line break characters.',
            );
        }
    }

    // Add a debug header listing the addresses being removed.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    protected function addAddressDebugHeader(
        string $header,
        vec<Address> $addresses,
    ): this {
        $this->message->getHeaders()->addTextHeader(
            $header,
            Str\join(Vec\map($addresses, $a ==> $a->toString()), ', '),
        );
        return $this;
    }

    // Set the subject of the message.
    public function subject(string $subject): this {
        $this->message->subject($subject);
        return $this;
    }

    // Set the message priority level.
    public function priority(int $level): this {
        $this->message->priority($level);
        return $this;
    }

    // Attach a file to the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function attach(
        AttachmentFile $file,
        AttachmentOptions $options = shape(),
    ): this {
        if ($file is Attachable) {
            $file->toMailAttachment()->attachTo($this, $options);
            return $this;
        }
        $this->message->attachFromPath(
            $file,
            $options['as'] ?? null,
            $options['mime'] ?? null,
        );
        return $this;
    }

    // Attach in-memory data as an attachment.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function attachData(
        string $data,
        string $name,
        AttachmentOptions $options = shape(),
    ): this {
        $this->message->attach($data, $name, $options['mime'] ?? null);
        return $this;
    }

    // Embed a file in the message and get the CID.
    public function embed(AttachmentFile $file): string {
        if ($file is Attachable) {
            $attachment = $file->toMailAttachment();
            return $attachment->attachWith(
                ($path, $a) ==> $this->embedPart(
                    DataPart::fromPath($path, $a->as, $a->mime),
                ),
                ($data, $a) ==>
                    $this->embedPart(new DataPart($data(), $a->as, $a->mime)),
            );
        }
        return $this->embedPart(DataPart::fromPath($file));
    }

    // Embed in-memory data in the message and get the CID.
    public function embedData(
        string $data,
        string $name,
        ?string $contentType = null,
    ): string {
        return $this->embedPart(new DataPart($data, $name, $contentType));
    }

    private function embedPart(DataPart $part): string {
        $part->asInline();
        $this->message->addPart($part);
        return 'cid:'.$part->getContentId();
    }

    // Set the HTML body (forwarded to the Symfony message).
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function html(?string $body): this {
        $this->message->html($body);
        return $this;
    }

    // Set the text body (forwarded to the Symfony message).
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function text(?string $body): this {
        $this->message->text($body);
        return $this;
    }

    // The message headers (forwarded to the Symfony message).
    public function getHeaders(): Headers {
        return $this->message->getHeaders();
    }

    // Get the underlying Symfony Email instance.
    public function getSymfonyMessage(): Email {
        return $this->message;
    }
}
