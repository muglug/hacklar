namespace Illuminate\Contracts\Mail;

/**
 * A view renders the mail body from the view data. There is no Blade view
 * factory, so Laravel's view names are replaced by callbacks: a callback
 * returns rendered HTML or text, for example by rendering XHP.
 */
type MailView = (function(dict<string, mixed>): Awaitable<string>);

// Laravel's ['html' => ..., 'text' => ..., 'raw' => ...] view array.
type MailViews = shape(
    ?'html' => MailView,
    ?'text' => MailView,
    ?'raw' => string,
);

// send() takes a mailable or the views of the message.
case type MailableOrViews = Mailable | MailViews;

type MessageCallback = (function(\Illuminate\Mail\Message): void);

interface Mailer {
    // Begin the process of mailing a mailable class instance.
    public function to(
        \Illuminate\Mail\MailAddresses $users,
    ): \Illuminate\Mail\PendingMail;

    // Begin the process of mailing a mailable class instance.
    public function cc(
        \Illuminate\Mail\MailAddresses $users,
    ): \Illuminate\Mail\PendingMail;

    // Begin the process of mailing a mailable class instance.
    public function bcc(
        \Illuminate\Mail\MailAddresses $users,
    ): \Illuminate\Mail\PendingMail;

    // Send a new message with only a raw text part.
    public function raw(
        string $text,
        MessageCallback $callback,
    ): Awaitable<?\Illuminate\Mail\SentMessage>;

    // Send a new message using a view.
    public function send(
        MailableOrViews $view,
        dict<string, mixed> $data = dict[],
        ?MessageCallback $callback = null,
    ): Awaitable<?\Illuminate\Mail\SentMessage>;

    // Send a new message synchronously using a view.
    public function sendNow(
        MailableOrViews $mailable,
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        dict<string, mixed> $data = dict[],
        /* HAKANA_IGNORE[UnusedOptionalParameter] Laravel API. */
        ?MessageCallback $callback = null,
    ): Awaitable<?\Illuminate\Mail\SentMessage>;
}
