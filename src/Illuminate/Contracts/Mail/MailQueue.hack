namespace Illuminate\Contracts\Mail;

/* HAKANA_IGNORE[InterfaceSingleImplementor] Laravel's contract. */
interface MailQueue {
    // Queue a new e-mail message for sending; returns the job ID.
    public function queue(
        Mailable $view,
        ?string $queue = null,
    ): Awaitable<?string>;

    // Queue a new e-mail message for sending after $delay seconds.
    public function later(
        int $delay,
        Mailable $view,
        ?string $queue = null,
    ): Awaitable<?string>;
}
