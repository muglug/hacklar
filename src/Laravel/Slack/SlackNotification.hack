namespace Laravel\Slack;

// A notification the "slack" channel sends: Laravel's toSlack() method.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications implement this for each Slack notification. */
interface SlackNotification {
    public function toSlack(
        \HackCompat\Notifications\NotifiableEntity $notifiable,
    ): \Laravel\Slack\Message;
}
