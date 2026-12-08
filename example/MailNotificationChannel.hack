namespace App;

/**
 * The plain "mail" notification channel: sends the subject and text as a
 * raw message through the default mailer. Rich notification mail is a
 * Mailable in the plan's 'mail' field instead.
 */
final class MailNotificationChannel implements \Hacklar\NotificationChannel {
    public function __construct(
        private (function(): \Illuminate\Contracts\Mail\Factory) $mail,
    ) {}

    public async function send(
        string $to,
        string $subject,
        string $text,
    ): Awaitable<void> {
        $mail = $this->mail;
        await $mail()->mailer()->raw($text, $message ==> {
            $message->to($to)->subject($subject);
        });
    }
}
