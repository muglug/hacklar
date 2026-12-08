namespace App;

// A notification the "sms" channel sends: the text of the message.
interface SmsNotification {
    public function toSms(
        \HackCompat\Notifications\NotifiableEntity $notifiable,
    ): string;
}
