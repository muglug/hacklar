namespace Laravel\Slack\Testing;

use namespace HH\Lib\{C, Str, Vec};

// Records a Bot's posts and interaction answers instead of sending them.
// Messages are still validated, so a test catches one Slack would refuse.
final class FakeSlack implements \Laravel\Slack\Recorder {
    private vec<\Laravel\Slack\Post> $posts = vec[];

    public static function install(\Laravel\Slack\Bot $bot): this {
        $fake = new static();
        $bot->fake($fake);
        return $fake;
    }

    public function record(\Laravel\Slack\Post $post): void {
        $this->posts[] = $post;
    }

    public function sent(): vec<\Laravel\Slack\Post> {
        return $this->posts;
    }

    public function assertSent(
        (function(\Laravel\Slack\Post): bool) $matches,
    ): void {
        invariant(
            C\any($this->posts, $matches),
            "slacktest: expected a matching Slack message to be posted, but none was. Posted:\n%s",
            $this->describe(),
        );
    }

    public function assertSentTimes(int $count): void {
        $sent = C\count($this->posts);
        invariant(
            $sent === $count,
            "slacktest: expected %d Slack messages to be posted, but %d were. Posted:\n%s",
            $count,
            $sent,
            $this->describe(),
        );
    }

    public function assertNothingSent(): void {
        invariant(
            C\is_empty($this->posts),
            "slacktest: expected no Slack message, but %d were posted:\n%s",
            C\count($this->posts),
            $this->describe(),
        );
    }

    private function describe(): string {
        if (C\is_empty($this->posts)) return '  (nothing)';
        return Str\join(
            Vec\map(
                $this->posts,
                $post ==> {
                    $response = $post['response'];
                    $text = \json_encode($post['message']->text->text)
                        as string;
                    return $response is nonnull
                        ? Str\format(
                            '  %s in %s: %s',
                            (string)$response,
                            $post['route']->channel,
                            $text,
                        )
                        : Str\format(
                            '  to %s: %s',
                            $post['route']->toString(),
                            $text,
                        );
                },
            ),
            "\n",
        );
    }
}
