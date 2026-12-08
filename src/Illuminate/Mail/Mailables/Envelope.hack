namespace Illuminate\Mail\Mailables;

use namespace HH\Lib\{C, Dict, Vec};
use type HackCompat\Mime\Email;

case type EnvelopeAddress = Address | string;
case type EnvelopeAddresses = Address | string | vec<EnvelopeAddress>;

final class Envelope {
    use \Illuminate\Support\Traits\Conditionable;

    public ?Address $from;
    public vec<Address> $to;
    public vec<Address> $cc;
    public vec<Address> $bcc;
    public vec<Address> $replyTo;

    // Create a new message envelope instance.
    public function __construct(
        ?EnvelopeAddress $from = null,
        vec<EnvelopeAddress> $to = vec[],
        vec<EnvelopeAddress> $cc = vec[],
        vec<EnvelopeAddress> $bcc = vec[],
        vec<EnvelopeAddress> $replyTo = vec[],
        public ?string $subject = null,
        public vec<string> $tags = vec[],
        public dict<string, arraykey> $metadata = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        public vec<(function(Email): void)> $using = vec[],
    ) {
        $this->from = $from is string ? new Address($from) : $from;
        $this->to = self::normalizeAddresses($to);
        $this->cc = self::normalizeAddresses($cc);
        $this->bcc = self::normalizeAddresses($bcc);
        $this->replyTo = self::normalizeAddresses($replyTo);
    }

    // Normalize the given array of addresses.
    private static function normalizeAddresses(
        vec<EnvelopeAddress> $addresses,
    ): vec<Address> {
        return Vec\map(
            $addresses,
            $address ==> $address is string ? new Address($address) : $address,
        );
    }

    // Specify who the message will be "from".
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function from(EnvelopeAddress $address, ?string $name = null): this {
        $this->from =
            $address is string ? new Address($address, $name) : $address;
        return $this;
    }

    // Add a "to" recipient to the message envelope.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function to(EnvelopeAddresses $address, ?string $name = null): this {
        $this->to = Vec\concat($this->to, $this->wrap($address, $name));
        return $this;
    }

    // Add a "cc" recipient to the message envelope.
    public function cc(EnvelopeAddresses $address, ?string $name = null): this {
        $this->cc = Vec\concat($this->cc, $this->wrap($address, $name));
        return $this;
    }

    // Add a "bcc" recipient to the message envelope.
    public function bcc(
        EnvelopeAddresses $address,
        ?string $name = null,
    ): this {
        $this->bcc = Vec\concat($this->bcc, $this->wrap($address, $name));
        return $this;
    }

    // Add a "reply to" recipient to the message envelope.
    public function replyTo(
        EnvelopeAddresses $address,
        ?string $name = null,
    ): this {
        $this->replyTo =
            Vec\concat($this->replyTo, $this->wrap($address, $name));
        return $this;
    }

    private function wrap(
        EnvelopeAddresses $address,
        ?string $name,
    ): vec<Address> {
        if ($address is string && $name is nonnull)
            return vec[new Address($address, $name)];
        if ($address is vec<_>) return self::normalizeAddresses($address);
        return self::normalizeAddresses(vec[$address]);
    }

    // Set the subject of the message.
    public function subject(string $subject): this {
        $this->subject = $subject;
        return $this;
    }

    // Add "tags" to the message.
    public function tags(vec<string> $tags): this {
        $this->tags = Vec\concat($this->tags, $tags);
        return $this;
    }

    // Add a "tag" to the message.
    /* HAKANA_IGNORE[UnusedPublicOrProtectedMethod] Laravel API. */
    public function tag(string $tag): this {
        $this->tags[] = $tag;
        return $this;
    }

    // Add metadata to the message.
    public function metadata(string $key, arraykey $value): this {
        $this->metadata[$key] = $value;
        return $this;
    }

    // Add a callback that runs with the message instance.
    public function using((function(Email): void) $callback): this {
        $this->using[] = $callback;
        return $this;
    }

    // Determine if the message is from the given address.
    public function isFrom(string $address, ?string $name = null): bool {
        $from = $this->from;
        if ($from is null) return false;
        if ($name is null) return $from->address === $address;
        return $from->address === $address && $from->name === $name;
    }

    // Determine if the message has the given address as a recipient.
    public function hasTo(string $address, ?string $name = null): bool {
        return $this->hasRecipient($this->to, $address, $name);
    }

    // Determine if the message has the given address as a "cc" recipient.
    public function hasCc(string $address, ?string $name = null): bool {
        return $this->hasRecipient($this->cc, $address, $name);
    }

    // Determine if the message has the given address as a "bcc" recipient.
    public function hasBcc(string $address, ?string $name = null): bool {
        return $this->hasRecipient($this->bcc, $address, $name);
    }

    // Determine if the message has the given address as a "reply to" recipient.
    public function hasReplyTo(string $address, ?string $name = null): bool {
        return $this->hasRecipient($this->replyTo, $address, $name);
    }

    // Determine if the message has the given recipient.
    protected function hasRecipient(
        vec<Address> $recipients,
        string $address,
        ?string $name = null,
    ): bool {
        return C\any(
            $recipients,
            $recipient ==> $name is null
                ? $recipient->address === $address
                : $recipient->address === $address &&
                $recipient->name === $name,
        );
    }

    // Determine if the message has the given subject.
    public function hasSubject(string $subject): bool {
        return $this->subject === $subject;
    }

    // Determine if the message has the given metadata.
    public function hasMetadata(string $key, string $value): bool {
        $actual = $this->metadata[$key] ?? null;
        return $actual is nonnull && (string)$actual === $value;
    }
}
