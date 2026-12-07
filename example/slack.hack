namespace App;

use namespace Hacklar;
use namespace Laravel\Slack;

function slackBot(Hacklar\HttpClient $http, Hacklar\Clock $clock): Slack\Bot {
    return new Slack\Bot(
        $http,
        shape(
            'bot_token' => setting('SLACK_BOT_TOKEN', ''),
            'signing_secret' => setting('SLACK_SIGNING_SECRET', ''),
            'client_id' => setting('SLACK_CLIENT_ID', ''),
            'client_secret' => setting('SLACK_CLIENT_SECRET', ''),
        ),
        $clock,
        vec[AcknowledgeAction::class],
    );
}

// Posted with `slack:post CHANNEL`. Its button runs AcknowledgeAction.
function slackReviewMessage(string $review): Slack\Message {
    return (
        new Slack\Message(Slack\markdownf('Review %s is ready', $review))
    )->withBlocks(
        new Slack\Header('Review ready'),
        new Slack\Section(
            Slack\markdownf('Review *%s* needs a look.', $review),
        ),
        new Slack\Actions(vec[
            Slack\Button::run('Acknowledge', new AcknowledgeAction($review))
                ->withStyle(Slack\Style::PRIMARY),
        ]),
    );
}

final class AcknowledgeAction extends Slack\Action {
    public function __construct(public string $review) {}

    <<__Override>>
    public static function actionName(): string {
        return 'acknowledge';
    }

    public static function fromFields(dict<string, mixed> $fields): this {
        return new static(($fields['review'] ?? null) as string);
    }

    public function fields(): dict<string, mixed> {
        return dict['review' => $this->review];
    }

    public async function handle(
        Slack\Interaction $interaction,
    ): Awaitable<void> {
        await $interaction->reply(new Slack\Message(Slack\concat(
            Slack\markdownf('Review %s acknowledged by ', $this->review),
            Slack\mention($interaction->userId),
        )));
    }
}
