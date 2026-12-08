namespace Illuminate\Contracts\Mail;

use type Illuminate\Contracts\Bus\QueueingDispatcher;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface Mailable {
    // Send the message using the given mailer.
    public function send(
        Mailer $mailer,
    ): Awaitable<?\Illuminate\Mail\SentMessage>;

    // Queue the given message; returns the job ID.
    public function queue(QueueingDispatcher $queue): Awaitable<string>;

    // Deliver the queued message after $delay seconds.
    public function later(
        int $delay,
        QueueingDispatcher $queue,
    ): Awaitable<string>;

    // Set the recipients of the message.
    public function cc(
        \Illuminate\Mail\MailAddresses $address,
        ?string $name = null,
    ): this;

    // Set the recipients of the message.
    public function bcc(
        \Illuminate\Mail\MailAddresses $address,
        ?string $name = null,
    ): this;

    // Set the recipients of the message.
    public function to(
        \Illuminate\Mail\MailAddresses $address,
        ?string $name = null,
    ): this;

    // Set the locale of the message.
    /* HAKANA_IGNORE[UnusedReturnValue] Laravel's fluent API. */
    public function locale(?string $locale): this;

    // Set the name of the mailer that should be used to send the message.
    public function mailer(?string $mailer): this;
}
