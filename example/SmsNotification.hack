namespace App;

// A notification the "sms" channel sends: the text of the message.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications implement this for each SMS notification. */
interface SmsNotification {
    public function toSms(
        \HackCompat\Notifications\NotifiableEntity $notifiable,
    ): string;
}
