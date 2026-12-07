namespace Laravel\Slack;

// A message the bot posted, or an interaction's answer when response is set.
type Post = shape(
    'route' => \Laravel\Slack\Route,
    'message' => \Laravel\Slack\Message,
    'response' => ?\Laravel\Slack\Response,
);

// Receives posts instead of Slack, as Testing\FakeSlack does.
/* HAKANA_IGNORE[InterfaceSingleImplementor] Applications can record posts their own way. */
interface Recorder {
    public function record(\Laravel\Slack\Post $post): void;
}
