namespace HackCompat\Mime;

use namespace HH\Lib\{C, Regex, SecureRandom, Str, Vec};
use type HackCompat\Mime\Header\MailboxListHeader;

/**
 * Symfony Mime's Email, the message Laravel's mailer builds and its
 * transports send. Addresses, subject, priority and bodies are fields;
 * getHeaders() holds the other headers. toString() renders the MIME
 * message: quoted-printable text and HTML parts (multipart/alternative
 * when both are set), multipart/related for inline parts next to HTML, and
 * multipart/mixed with base64 attachments. Bcc is never rendered.
 */
final class Email {
    const int PRIORITY_HIGHEST = 1;
    const int PRIORITY_HIGH = 2;
    const int PRIORITY_NORMAL = 3;
    const int PRIORITY_LOW = 4;
    const int PRIORITY_LOWEST = 5;

    private vec<Address> $from = vec[];
    private ?Address $sender = null;
    private ?Address $returnPath = null;
    private vec<Address> $to = vec[];
    private vec<Address> $cc = vec[];
    private vec<Address> $bcc = vec[];
    private vec<Address> $replyTo = vec[];
    private ?string $subject = null;
    private ?int $priority = null;
    private ?string $text = null;
    private ?string $html = null;
    private vec<DataPart> $attachments = vec[];
    private Headers $headers;

    public function __construct() {
        $this->headers = new Headers();
    }

    public function __clone(): void {
        $this->headers = new Headers(...$this->headers->all());
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function from(AddressValue ...$addresses): this {
        $this->from = self::addresses($addresses);
        return $this;
    }

    public function getFrom(): vec<Address> {
        return $this->from;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function sender(AddressValue $address): this {
        $this->sender = Address::create($address);
        return $this;
    }

    public function getSender(): ?Address {
        return $this->sender;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function returnPath(AddressValue $address): this {
        $this->returnPath = Address::create($address);
        return $this;
    }

    public function getReturnPath(): ?Address {
        return $this->returnPath;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function to(AddressValue ...$addresses): this {
        $this->to = self::addresses($addresses);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function addTo(AddressValue ...$addresses): this {
        $this->to = Vec\concat($this->to, self::addresses($addresses));
        return $this;
    }

    public function getTo(): vec<Address> {
        return $this->to;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function cc(AddressValue ...$addresses): this {
        $this->cc = self::addresses($addresses);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function addCc(AddressValue ...$addresses): this {
        $this->cc = Vec\concat($this->cc, self::addresses($addresses));
        return $this;
    }

    public function getCc(): vec<Address> {
        return $this->cc;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function bcc(AddressValue ...$addresses): this {
        $this->bcc = self::addresses($addresses);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function addBcc(AddressValue ...$addresses): this {
        $this->bcc = Vec\concat($this->bcc, self::addresses($addresses));
        return $this;
    }

    public function getBcc(): vec<Address> {
        return $this->bcc;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function replyTo(AddressValue ...$addresses): this {
        $this->replyTo = self::addresses($addresses);
        return $this;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function addReplyTo(AddressValue ...$addresses): this {
        $this->replyTo =
            Vec\concat($this->replyTo, self::addresses($addresses));
        return $this;
    }

    public function getReplyTo(): vec<Address> {
        return $this->replyTo;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function subject(string $subject): this {
        $this->subject = $subject;
        return $this;
    }

    public function getSubject(): ?string {
        return $this->subject;
    }

    // 1 (highest) to 5 (lowest); out-of-range values are clamped.
    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function priority(int $priority): this {
        $this->priority = $priority < 1 ? 1 : ($priority > 5 ? 5 : $priority);
        return $this;
    }

    public function getPriority(): int {
        return $this->priority ?? self::PRIORITY_NORMAL;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function text(?string $body): this {
        $this->text = $body;
        return $this;
    }

    public function getTextBody(): ?string {
        return $this->text;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function html(?string $body): this {
        $this->html = $body;
        return $this;
    }

    public function getHtmlBody(): ?string {
        return $this->html;
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function attach(
        string $body,
        ?string $name = null,
        ?string $contentType = null,
    ): this {
        return $this->addPart(new DataPart($body, $name, $contentType));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function attachFromPath(
        string $path,
        ?string $name = null,
        ?string $contentType = null,
    ): this {
        return $this->addPart(DataPart::fromPath($path, $name, $contentType));
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function embed(
        string $body,
        ?string $name = null,
        ?string $contentType = null,
    ): this {
        return $this->addPart(
            (new DataPart($body, $name, $contentType))->asInline(),
        );
    }

    /* HAKANA_IGNORE[UnusedReturnValue] Symfony returns the message. */
    public function addPart(DataPart $part): this {
        $this->attachments[] = $part;
        return $this;
    }

    public function getAttachments(): vec<DataPart> {
        return $this->attachments;
    }

    public function getHeaders(): Headers {
        return $this->headers;
    }

    // A Message-ID on the domain of the sender, as Symfony generates.
    public function generateMessageId(): string {
        $sender = $this->sender ?? C\first($this->from);
        $address = $sender?->getAddress() ?? '';
        $at = Str\search_last($address, '@');
        $domain = $at is null ? 'symfony' : Str\slice($address, $at + 1);
        return \bin2hex(SecureRandom\string(16)).'@'.$domain;
    }

    public function ensureValidity(): void {
        if (
            $this->text is null &&
            $this->html is null &&
            C\is_empty($this->attachments)
        ) {
            throw new \LogicException(
                'A message must have a text or an HTML part or attachments.',
            );
        }
        if (C\is_empty($this->from) && $this->sender is null) {
            throw new \LogicException(
                'An email must have a "From" or a "Sender" header.',
            );
        }
    }

    // The message headers, with Date and MIME-Version added and Bcc left out.
    public function getPreparedHeaders(): Headers {
        $headers = new Headers();
        $returnPath = $this->returnPath;
        if ($returnPath is nonnull)
            $headers->addTextHeader(
                'Return-Path',
                '<'.$returnPath->getEncodedAddress().'>',
            );
        $sender = $this->sender;
        if ($sender is nonnull)
            $headers->add(new MailboxListHeader('Sender', vec[$sender]));
        foreach (
            vec[
                tuple('From', $this->from),
                tuple('Reply-To', $this->replyTo),
                tuple('To', $this->to),
                tuple('Cc', $this->cc),
            ] as list($name, $addresses)
        ) {
            if (!C\is_empty($addresses))
                $headers->add(new MailboxListHeader($name, $addresses));
        }
        $subject = $this->subject;
        if ($subject is nonnull) $headers->addTextHeader('Subject', $subject);
        if (!$this->headers->has('Date'))
            $headers->addTextHeader(
                'Date',
                (\gmdate('D, d M Y H:i:s') as string).' +0000',
            );
        $priority = $this->priority;
        if ($priority is nonnull)
            $headers->addTextHeader(
                'X-Priority',
                (string)$priority.' ('.self::PRIORITY_NAMES[$priority].')',
            );
        foreach ($this->headers->all() as $header)
            $headers->add($header);
        $headers->addTextHeader('MIME-Version', '1.0');
        return $headers;
    }

    const dict<int, string> PRIORITY_NAMES = dict[
        1 => 'Highest',
        2 => 'High',
        3 => 'Normal',
        4 => 'Low',
        5 => 'Lowest',
    ];

    public function toString(): string {
        return $this->getPreparedHeaders()->toString().$this->bodyToString();
    }

    // The body part: its own headers, a blank line and its content.
    public function bodyToString(): string {
        $text = $this->text;
        $html = $this->html;
        $parts = vec[];
        if ($text is nonnull) $parts[] = self::textPart('plain', $text);
        if ($html is nonnull) $parts[] = self::textPart('html', $html);
        $body = C\count($parts) > 1
            ? self::multipart('alternative', $parts)
            : (C\first($parts) ?? self::textPart('plain', ''));
        $inline = Vec\filter(
            $this->attachments,
            $part ==> $part->getDisposition() === 'inline',
        );
        $attached = Vec\filter(
            $this->attachments,
            $part ==> $part->getDisposition() !== 'inline',
        );
        if (!C\is_empty($inline) && $html is nonnull) {
            $body = self::multipart(
                'related',
                Vec\concat(vec[$body], Vec\map($inline, $p ==> $p->toString())),
            );
        } else {
            $attached = Vec\concat($inline, $attached);
        }
        if (!C\is_empty($attached)) {
            $body = self::multipart(
                'mixed',
                Vec\concat(
                    vec[$body],
                    Vec\map($attached, $p ==> $p->toString()),
                ),
            );
        }
        return $body;
    }

    private static function textPart(string $subtype, string $body): string {
        $normalized = Regex\replace($body, re'/\r\n|\r|\n/', "\r\n");
        $encoded = \quoted_printable_encode($normalized) ?? '';
        return 'Content-Type: text/'.
            $subtype.
            "; charset=utf-8\r\n".
            "Content-Transfer-Encoding: quoted-printable\r\n\r\n".
            $encoded;
    }

    private static function multipart(
        string $subtype,
        vec<string> $parts,
    ): string {
        $boundary = SecureRandom\string(
            16,
            'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789',
        );
        $out = 'Content-Type: multipart/'.
            $subtype.
            '; boundary='.
            $boundary.
            "\r\n\r\n";
        foreach ($parts as $part)
            $out .= '--'.$boundary."\r\n".$part."\r\n";
        return $out.'--'.$boundary."--\r\n";
    }

    private static function addresses(
        vec<AddressValue> $addresses,
    ): vec<Address> {
        return Vec\map($addresses, $address ==> Address::create($address));
    }
}
