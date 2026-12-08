namespace Illuminate\Mail;

use type Illuminate\Contracts\Mail\{
    Mailable as MailableContract,
    Mailer as MailerContract,
    MailQueue,
};

<<__Sealed(\Illuminate\Support\Testing\Fakes\PendingMailFake::class)>>
class PendingMail {
    use \Illuminate\Support\Traits\Conditionable;

    // The locale of the message.
    protected ?string $locale = null;

    // The "to" recipients of the message.
    protected ?MailAddresses $to = null;

    // The "cc" recipients of the message.
    protected ?MailAddresses $cc = null;

    // The "bcc" recipients of the message.
    protected ?MailAddresses $bcc = null;

    // Create a new mailable mailer instance.
    public function __construct(protected MailerContract $mailer) {}

    // Set the locale of the message.
    public function locale(?string $locale): this {
        $this->locale = $locale;
        return $this;
    }

    // Set the recipients of the message.
    public function to(MailAddresses $users): this {
        $this->to = $users;
        return $this;
    }

    // Set the recipients of the message.
    public function cc(MailAddresses $users): this {
        $this->cc = $users;
        return $this;
    }

    // Set the recipients of the message.
    public function bcc(MailAddresses $users): this {
        $this->bcc = $users;
        return $this;
    }

    // Send a new mailable message instance.
    public function send(MailableContract $mailable): Awaitable<?SentMessage> {
        return $this->mailer->send($this->fill($mailable));
    }

    // Send a new mailable message instance synchronously.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function sendNow(
        MailableContract $mailable,
    ): Awaitable<?SentMessage> {
        return $this->mailer->sendNow($this->fill($mailable));
    }

    // Push the given mailable onto the queue; returns the job ID.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function queue(MailableContract $mailable): Awaitable<?string> {
        return $this->mailQueue()->queue($this->fill($mailable));
    }

    // Deliver the queued message after $delay seconds.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function later(
        int $delay,
        MailableContract $mailable,
    ): Awaitable<?string> {
        return $this->mailQueue()->later($delay, $this->fill($mailable));
    }

    private function mailQueue(): MailQueue {
        $mailer = $this->mailer;
        if (!($mailer is MailQueue)) {
            throw
                new \InvalidArgumentException('The mailer cannot queue mail.');
        }
        return $mailer;
    }

    // Populate the mailable with the addresses.
    protected function fill(MailableContract $mailable): MailableContract {
        $to = $this->to;
        $cc = $this->cc;
        $bcc = $this->bcc;
        if ($to is nonnull) $mailable->to($to);
        if ($cc is nonnull) $mailable->cc($cc);
        if ($bcc is nonnull) $mailable->bcc($bcc);
        if ($this->locale is nonnull) $mailable->locale($this->locale);
        return $mailable;
    }
}
