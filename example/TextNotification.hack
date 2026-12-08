namespace App;

use type HackCompat\Notifications\NotifiableEntity;

/**
 * A subject and text sent on the given channels: mail, sms or slack. The
 * notify command sends it to an on-demand notifiable; QueuedTextNotification
 * queues it.
 */
/* HAKANA_IGNORE[MissingFinalOrAbstract] QueuedTextNotification queues it. */
class TextNotification
    extends \Illuminate\Notifications\Notification
    implements SmsNotification, \Laravel\Slack\SlackNotification {
    public function __construct(
        public vec<string> $channels,
        public string $subject,
        public string $text,
    ) {}

    <<__Override>>
    public function via(NotifiableEntity $_notifiable): vec<string> {
        return $this->channels;
    }

    <<__Override>>
    public function toMail(NotifiableEntity $_notifiable): mixed {
        return (new \Illuminate\Notifications\Messages\MailMessage())
            ->subject($this->subject)
            ->line($this->text);
    }

    public function toSms(NotifiableEntity $_notifiable): string {
        return $this->subject."\n".$this->text;
    }

    public function toSlack(
        NotifiableEntity $_notifiable,
    ): \Laravel\Slack\Message {
        return new \Laravel\Slack\Message(
            \Laravel\Slack\markdownf("*%s*\n%s", $this->subject, $this->text),
        );
    }

    // The queued form's data, for the queued notification registry.
    public function toQueued(): dict<string, mixed> {
        return dict[
            'channels' => $this->channels,
            'subject' => $this->subject,
            'text' => $this->text,
        ];
    }
}
