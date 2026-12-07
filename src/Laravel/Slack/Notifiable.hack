namespace Laravel\Slack;

// A notifiable that receives Slack notifications.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications route their own notifiables. */
interface Notifiable {
    public function slackRoute(): \Laravel\Slack\Route;
}
