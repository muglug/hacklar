namespace Hacklar\Test;

use namespace Hacklar;
use namespace HH\Lib\{C, Str, Vec};
use namespace Laravel\Slack;

final class ApproveRefund extends Slack\Action {
    public function __construct(public int $refund) {}

    <<__Override>>
    public static function actionName(): string {
        return 'refund.approve';
    }

    public static function fromFields(dict<string, mixed> $fields): this {
        return new static(($fields['refund'] ?? null) as int);
    }

    public function fields(): dict<string, mixed> {
        return dict['refund' => $this->refund];
    }

    <<__Override>>
    public function jobOptions(): Hacklar\JobOptions {
        return shape('tries' => 3);
    }

    public async function handle(Slack\Interaction $i): Awaitable<void> {
        await $i->reply(new Slack\Message(Slack\markdownf(
            'Refund %d by %s in %s/%s',
            $this->refund,
            $i->userId,
            $i->teamId,
            $i->channelId,
        )));
    }
}

final class AssignTicket extends Slack\Action {
    public function __construct(public string $ticket) {}

    public static function fromFields(dict<string, mixed> $fields): this {
        return new static(($fields['ticket'] ?? null) as string);
    }

    public function fields(): dict<string, mixed> {
        return dict['ticket' => $this->ticket];
    }

    public async function handle(Slack\Interaction $i): Awaitable<void> {
        if ($i->selectedUser === '') {
            await $i->delete();
            return;
        }
        await $i->update(new Slack\Message(Slack\concat(
            Slack\markdownf('%s assigned to ', $this->ticket),
            Slack\mention($i->selectedUser),
        )));
    }
}

final class SameNamedAction extends Slack\Action {
    <<__Override>>
    public static function actionName(): string {
        return 'refund.approve';
    }

    public static function fromFields(dict<string, mixed> $_fields): this {
        return new static();
    }

    public function fields(): dict<string, mixed> {
        return dict[];
    }

    public async function handle(Slack\Interaction $_i): Awaitable<void> {}
}

final class SlackUser implements Slack\Notifiable {
    public function slackRoute(): Slack\Route {
        return Slack\Route::channel('U5');
    }
}

function slack_decode(string $json): mixed {
    return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
}

function slack_at(mixed $value, vec<arraykey> $path): mixed {
    foreach ($path as $key) {
        if ($value is dict<_, _>) {
            $value = $value[$key] ?? null;
        } else if ($value is vec<_> && $key is int) {
            $value = $value[$key] ?? null;
        } else {
            return null;
        }
    }
    return $value;
}

function slack_problems(Slack\Message $message): string {
    try {
        $message->validate();
        return '';
    } catch (Slack\InvalidMessageException $error) {
        return $error->getMessage();
    }
}

function slack_request(
    string $secret,
    int $at,
    dict<string, mixed> $payload,
): \Illuminate\Http\Request {
    $body = 'payload='.\urlencode(\json_encode($payload) as string);
    return new \Illuminate\Http\Request(
        'POST',
        '/slack/interactions',
        $body,
        dict[
            'X-Slack-Request-Timestamp' => (string)$at,
            'X-Slack-Signature' => 'v0='.
                (\hash_hmac('sha256', 'v0:'.$at.':'.$body, $secret) as string),
        ],
    );
}

function slack_payload(
    dict<string, mixed> $element,
    dict<string, mixed> $extra = dict[],
): dict<string, mixed> {
    return dict[
        'type' => 'block_actions',
        'user' => dict['id' => 'U1', 'team_id' => 'T0'],
        'team' => dict['id' => 'T1'],
        'container' => dict['channel_id' => 'C1', 'message_ts' => '1.2'],
        'response_url' => 'https://hooks.slack.com/actions/1',
        'actions' => vec[\HH\Lib\Dict\merge($element, $extra)],
    ];
}

function slack_text_and_blocks(): void {
    invariant(
        Slack\escape('a & <b>')->text === 'a &amp; &lt;b&gt;' &&
            Slack\markdownf('*%s* %s %d%%', '<x>', Slack\md('_raw_'), 5)
                ->text ===
                '*&lt;x&gt;* _raw_ 5%' &&
            Slack\mention('U|1')->text === '<@U%7C1>' &&
            Slack\link('https://e.test/?a=<1>', 'A & B')->text ===
                '<https://e.test/?a=%3C1%3E|A &amp; B>' &&
            Slack\date(0)->text ===
                '<!date^0^{date_short_pretty} at {time}|1970-01-01 00:00 UTC>',
        'Slack text helpers escape user text and keep Markdown',
    );
    invariant(
        Slack\Action::id('x', 'button', '{"review":"R1"}') === 'x#f383ec18',
        'Action IDs hash like the Go package',
    );
    $button = Slack\Button::run('Approve', new ApproveRefund(7))
        ->withStyle(Slack\Style::PRIMARY)
        ->withConfirm(new Slack\Confirm('Refund it?'));
    $message = (new Slack\Message(Slack\md('Refund')))
        ->withBlocks(
            new Slack\Header('Refund'),
            new Slack\Section(
                Slack\md('*7*'),
                vec[new Slack\Field(Slack\md('Amount'), Slack\md('$5'))],
                $button,
            ),
            new Slack\Divider(),
            new Slack\Image('https://e.test/a.png', 'chart', 'Chart'),
            new Slack\Context(vec[
                Slack\md('ctx'),
                new Slack\Image('https://e.test/i.png', 'icon'),
            ]),
            new Slack\Actions(vec[
                Slack\Button::link('Open', 'https://e.test'),
                new Slack\Select(
                    vec[
                        new Slack\Option('One', new ApproveRefund(1)),
                        new Slack\Option('Two', new ApproveRefund(2)),
                    ],
                    'Pick',
                ),
                new Slack\Overflow(
                    vec[new Slack\Option('Three', new ApproveRefund(3))],
                ),
                new Slack\UsersSelect(new AssignTicket('T-1'), 'Assignee'),
                new Slack\ConversationsSelect(
                    new AssignTicket('T-2'),
                    'Channel',
                ),
            ]),
            new Slack\JSONBlock(dict['type' => 'divider']),
        )
        ->inThread('9.9', true)
        ->postedAs('Refunds', ':moneybag:', 'https://e.test/bot.png')
        ->withoutLinkPreviews()
        ->withoutMediaPreviews();
    $message->validate();
    $json = $message->toJson();
    $wire = slack_decode($json);
    $accessory = vec['blocks', 1, 'accessory'];
    invariant(
        Str\starts_with(
            $json,
            '{"text":"Refund","blocks":[{"type":"header","text":{"type":"plain_text","text":"Refund"}},',
        ) &&
            Str\ends_with(
                $json,
                '{"type":"divider"}],"thread_ts":"9.9","reply_broadcast":true,"username":"Refunds","icon_emoji":":moneybag:","icon_url":"https://e.test/bot.png","unfurl_links":false,"unfurl_media":false}',
            ) &&
            slack_at($wire, vec['blocks', 1, 'fields']) ===
                vec[dict['type' => 'mrkdwn', 'text' => "*Amount*\n\$5"]] &&
            slack_at($wire, Vec\concat($accessory, vec['value'])) ===
                '{"refund":7}' &&
            slack_at($wire, Vec\concat($accessory, vec['action_id'])) ===
                Slack\Action::id('refund.approve', 'button', '{"refund":7}') &&
            slack_at($wire, Vec\concat($accessory, vec['style'])) ===
                'primary' &&
            slack_at($wire, Vec\concat($accessory, vec['confirm', 'title'])) ===
                dict['type' => 'plain_text', 'text' => 'Are you sure?'] &&
            slack_at($wire, vec['blocks', 5, 'elements', 1, 'action_id']) ===
                Slack\Action::id(
                    'refund.approve',
                    'static_select',
                    "{\"refund\":1}\n{\"refund\":2}",
                ) &&
            slack_at($wire, vec['blocks', 5, 'elements', 3, 'action_id']) ===
                'Hacklar\\Test\\AssignTicket#{"ticket":"T-1"}' &&
            slack_at($wire, vec['blocks', 5, 'elements', 4, 'placeholder']) ===
                dict['type' => 'plain_text', 'text' => 'Channel'] &&
            slack_at($wire, vec['blocks', 3, 'title']) ===
                dict['type' => 'plain_text', 'text' => 'Chart'],
        'Slack messages encode to Block Kit',
    );
    $plain = (string $text) ==> dict['type' => 'plain_text', 'text' => $text];
    $custom = (
        new Slack\Button(
            'Delete',
            '',
            new ApproveRefund(9),
            Slack\Style::DANGER,
            new Slack\Confirm('Gone for good.', 'Delete it?', 'Delete', 'Keep'),
        )
    )->element();
    invariant(
        slack_at($custom, vec['style']) === 'danger' &&
            slack_at($custom, vec['confirm']) ===
                dict[
                    'title' => $plain('Delete it?'),
                    'text' => $plain('Gone for good.'),
                    'confirm' => $plain('Delete'),
                    'deny' => $plain('Keep'),
                ] &&
            (new Slack\Message(Slack\md('x'), vec[new Slack\Divider()]))
                ->toJson() ===
                '{"text":"x","blocks":[{"type":"divider"}]}',
        'Slack buttons carry a style and a labelled confirmation',
    );
    $copy = Slack\Message::fromJson($json);
    invariant(
        $copy->toJson() === $json &&
            C\count($copy->blocks) === 7 &&
            $copy->blocks[0] is Slack\JSONBlock &&
            Str\starts_with(
                $message->builderUrl(),
                'https://app.slack.com/block-kit-builder#%7B%22blocks%22%3A',
            ) &&
            !Str\contains($message->builderUrl(), '+'),
        'Slack messages round-trip through JSON',
    );

    $problems = vec[];
    try {
        (new Slack\Message(Slack\md('')))->withBlocks(new Slack\Section())
            ->validate();
    } catch (Slack\InvalidMessageException $error) {
        $problems = $error->problems;
    }
    invariant(
        $problems ===
            vec[
                'the message: has no text',
                'block 1 (section): needs text or fields',
            ],
        'Slack lists each problem',
    );
    $long = Str\repeat('a', 151);
    invariant(
        slack_problems(new Slack\Message(Slack\md(''))) ===
            "slack: the message can't be sent: the message: has no text" &&
            slack_problems(
                (new Slack\Message(Slack\md('x')))->withBlocks(
                    new Slack\Header($long),
                ),
            ) ===
                "slack: the message can't be sent: block 1 (header): text has 151 characters; Slack allows 150" &&
            slack_problems(
                (new Slack\Message(Slack\md('x')))->withBlocks(
                    new Slack\Section(Slack\md(Str\repeat('é', 3001))),
                ),
            ) ===
                "slack: the message can't be sent: block 1 (section): text has 3,001 characters; Slack allows 3,000" &&
            Str\contains(
                slack_problems(
                    (new Slack\Message(Slack\md('x')))->withBlocks(
                        ...Vec\fill(51, new Slack\Divider())
                    ),
                ),
                'the message: has 51 blocks; Slack allows 50',
            ),
        'Slack messages are checked against Block Kit limits',
    );
    $bad = slack_problems(
        (new Slack\Message(Slack\md('x')))->withBlocks(
            new Slack\Section(),
            new Slack\Actions(vec[
                new Slack\Button(
                    'Both',
                    'https://e.test',
                    new ApproveRefund(1),
                ),
                new Slack\Overflow(
                    Vec\fill(6, new Slack\Option('o', new ApproveRefund(1))),
                ),
                new Slack\Select(vec[
                    new Slack\Option('a', new ApproveRefund(1)),
                    new Slack\Option('b', new AssignTicket('T')),
                ]),
                new Slack\Image('https://e.test/i.png', 'i'),
            ]),
            new Slack\Context(
                vec[new Slack\Image('https://e.test/i.png', 'i', 'T')],
            ),
        ),
    );
    invariant(
        Str\contains($bad, 'block 1 (section): needs text or fields') &&
            Str\contains(
                $bad,
                'block 2 (actions): has a button with a URL and an action; give it one',
            ) &&
            Str\contains(
                $bad,
                "has 6 an overflow menu's options; Slack allows 1 to 5",
            ) &&
            Str\contains(
                $bad,
                "has options with the actions refund.approve and Hacklar\\Test\\AssignTicket",
            ) &&
            Str\contains($bad, 'has an image; images go in sections') &&
            Str\contains($bad, 'block 3 (context): has an image with a title'),
        'Slack reports every problem in a message',
    );
}

async function slack_routes_and_install(): Awaitable<void> {
    $replies = vec[
        shape('status' => 200, 'body' => '{"ok":true}'),
        shape('status' => 200, 'body' => 'ok'),
        shape('status' => 200, 'body' => '{"ok":false,"error":"ratelimited"}'),
        shape('status' => 200, 'body' => '{"ok":false,"error":"invalid_auth"}'),
        shape('status' => 429, 'body' => ''),
        shape('status' => 404, 'body' => 'no_service'),
        shape(
            'status' => 200,
            'body' => \json_encode(dict[
                'ok' => true,
                'access_token' => 'xoxb-1',
                'scope' => 'chat:write,commands',
                'bot_user_id' => 'B1',
                'team' => dict['id' => 'T1', 'name' => 'Team'],
                'incoming_webhook' => dict[
                    'channel_id' => 'C1',
                    'channel' => '#general',
                    'url' => 'https://hooks.slack.com/services/1',
                ],
            ]) as string,
        ),
        shape('status' => 200, 'body' => '{"ok":false,"error":"invalid_code"}'),
    ];
    $count = new \HH\Lib\Ref(0);
    $http = new Hacklar\Testing\FakeHttpClient($_ ==> {
        $reply = $replies[$count->value];
        $count->value++;
        return $reply;
    });
    $bot = new Slack\Bot(
        $http,
        shape(
            'bot_token' => 'xoxb-default',
            'client_id' => '123.456',
            'client_secret' => 'secret',
        ),
        new Hacklar\Clock(),
    );
    $message = new Slack\Message(Slack\md('Hello'));
    await $bot->post(Slack\Route::channel('C1', 'xoxb-route'), $message);
    await $bot->post(
        Slack\Route::webhook('https://hooks.slack.com/services/1'),
        $message,
    );
    $sent = $http->sent();
    invariant(
        $sent[0]['url'] === 'https://slack.com/api/chat.postMessage' &&
            ($sent[0]['headers']['Authorization'] ?? '') ===
                'Bearer xoxb-route' &&
            $sent[0]['body'] === '{"channel":"C1","text":"Hello"}' &&
            $sent[1]['url'] === 'https://hooks.slack.com/services/1' &&
            !C\contains_key($sent[1]['headers'], 'Authorization') &&
            $sent[1]['body'] === '{"text":"Hello"}',
        'Slack posts to channels with a token and to webhooks',
    );
    $rejections = vec[];
    for ($i = 0; $i < 4; $i++) {
        try {
            await $bot->post(Slack\Route::channel('C1'), $message);
        } catch (Slack\RejectedException $error) {
            $rejections[] =
                tuple($error->status, $error->slackCode, $error->permanent());
        }
    }
    invariant(
        $rejections ===
            vec[
                tuple(200, 'ratelimited', false),
                tuple(200, 'invalid_auth', true),
                tuple(429, '', false),
                tuple(404, '', true),
            ] &&
            ($http->sent()[2]['headers']['Authorization'] ?? '') ===
                'Bearer xoxb-default',
        'Slack rejections say whether a retry can help',
    );
    $misrouted = vec[];
    foreach (
        vec[
            new Slack\Route('C1', '', 'https://hooks.slack.com/services/1'),
            new Slack\Route(),
        ] as $route
    ) {
        try {
            await $bot->post($route, $message);
        } catch (\InvalidArgumentException $error) {
            $misrouted[] = $error->getMessage();
        }
    }
    try {
        await (new Slack\Bot($http, shape(), new Hacklar\Clock()))->post(
            Slack\Route::channel('C1'),
            $message,
        );
    } catch (\InvalidArgumentException $error) {
        $misrouted[] = $error->getMessage();
    }
    invariant(
        C\count($misrouted) === 3 &&
            Str\contains($misrouted[0], 'has a channel and a webhook') &&
            Str\contains($misrouted[1], 'has no channel or webhook') &&
            Str\contains($misrouted[2], 'SLACK_BOT_TOKEN') &&
            C\count($http->sent()) === 6 &&
            Slack\Route::channel('C1', 'xoxb')->toString() ===
                'C1 with token [redacted]' &&
            Slack\Route::webhook('https://hooks.slack.com/x')->toString() ===
                'webhook [redacted]',
        'Slack routes need a channel or a webhook and a token',
    );

    invariant(
        $bot->authorizeUrl('state 1', 'chat:write', 'commands') ===
            'https://slack.com/oauth/v2/authorize?client_id=123.456&scope=chat%3Awrite%2Ccommands&state=state+1',
        'Slack builds the OAuth authorize URL',
    );
    $installation = await $bot->install('code-1');
    invariant(
        $installation ===
            shape(
                'bot_token' => 'xoxb-1',
                'bot_user_id' => 'B1',
                'team_id' => 'T1',
                'team_name' => 'Team',
                'scopes' => vec['chat:write', 'commands'],
                'webhook' => shape(
                    'channel_id' => 'C1',
                    'channel' => '#general',
                    'url' => 'https://hooks.slack.com/services/1',
                ),
            ) &&
            $http->sent()[6]['url'] ===
                'https://slack.com/api/oauth.v2.access' &&
            $http->sent()[6]['body'] ===
                'client_id=123.456&client_secret=secret&code=code-1',
        'Slack installs exchange the code for a bot token',
    );
    $refused = '';
    try {
        await $bot->install('bad');
    } catch (Slack\RejectedException $error) {
        $refused = $error->slackCode;
    }
    invariant($refused === 'invalid_code', 'Slack reports refused installs');

    $faked = new Slack\Bot($http, shape(), new Hacklar\Clock());
    $fake = Slack\Testing\FakeSlack::install($faked);
    $fake->assertNothingSent();
    await (new Slack\SlackChannel($faked))->sendText('C9', 'Subject', 'a < b');
    await (new Slack\SlackChannel($faked))
        ->sendText('https://hooks.slack.com/services/2', 'S', 'T');
    $fake->assertSentTimes(2);
    $fake->assertSent(
        $post ==> $post['route']->channel === 'C9' &&
            $post['message']->text->text === "*Subject*\na &lt; b",
    );
    $fake->assertSent(
        $post ==>
            $post['route']->webhook === 'https://hooks.slack.com/services/2',
    );
    await (new Slack\SlackChannel($faked))
        ->notify(new SlackUser(), new Slack\Message(Slack\md('Hi')));
    $sent = $fake->sent();
    invariant(
        C\count($sent) === 3 &&
            $sent[2]['route']->channel === 'U5' &&
            $sent[2]['response'] is null &&
            C\count($http->sent()) === 8,
        'A faked bot records notifications and sends nothing',
    );
}

async function slack_interactions(): Awaitable<void> {
    $secret = 'signing-secret';
    $at = 1700000000;
    $clock = new Hacklar\Clock('UTC', $at);
    $http = new Hacklar\Testing\FakeHttpClient(
        $_ ==> shape('status' => 200, 'body' => 'ok'),
    );
    $bot = new Slack\Bot(
        $http,
        shape('signing_secret' => $secret),
        $clock,
        vec[ApproveRefund::class, AssignTicket::class],
    );
    invariant(
        $bot->actionNames() ===
            keyset['refund.approve', 'Hacklar\\Test\\AssignTicket'],
        'Slack registers actions by name',
    );
    $duplicate = '';
    try {
        new Slack\Bot(
            $http,
            shape(),
            $clock,
            vec[ApproveRefund::class, SameNamedAction::class],
        );
    } catch (\InvalidArgumentException $error) {
        $duplicate = $error->getMessage();
    }
    invariant(
        Str\contains($duplicate, 'are both named refund.approve'),
        'Slack rejects two actions with one name',
    );

    $button = Slack\Button::run('Approve', new ApproveRefund(7))->element();
    $press = slack_payload(dict[
        'type' => 'button',
        'action_id' => slack_at($button, vec['action_id']),
        'value' => slack_at($button, vec['value']),
    ]);
    $response = await $bot->interactions(slack_request($secret, $at, $press));
    invariant(
        $response->status === 200 &&
            $response->body === '' &&
            $http->sent()[0]['url'] === 'https://hooks.slack.com/actions/1' &&
            $http->sent()[0]['body'] ===
                '{"response_type":"ephemeral","replace_original":false,"text":"Refund 7 by U1 in T1/C1"}',
        'Slack button presses run their action, which replies',
    );

    $lines = new \HH\Lib\Ref(vec[]);
    $logged = new Slack\Bot(
        $http,
        shape('signing_secret' => $secret),
        $clock,
        vec[ApproveRefund::class],
        null,
        new \Illuminate\Log\Logger(Hacklar\LogLevel::DEBUG, $line ==> {
            $lines->value[] = $line;
        }),
    );
    $statuses = vec[
        (await $bot->interactions(slack_request('wrong', $at, $press)))->status,
        (
            await $bot->interactions(slack_request($secret, $at - 301, $press))
        )->status,
        (
            await (new Slack\Bot($http, shape(), $clock))->interactions(
                slack_request($secret, $at, $press),
            )
        )->status,
        (
            await $bot->interactions(new \Illuminate\Http\Request(
                'POST',
                '/slack/interactions',
                'payload=nope',
                dict[
                    'X-Slack-Request-Timestamp' => (string)$at,
                    'X-Slack-Signature' => 'v0='.
                        (
                            \hash_hmac(
                                'sha256',
                                'v0:'.$at.':payload=nope',
                                $secret,
                            ) as string
                        ),
                ],
            ))
        )->status,
        (
            await $logged->interactions(slack_request(
                $secret,
                $at,
                slack_payload(dict[
                    'type' => 'button',
                    'action_id' => 'unknown#1',
                    'value' => '{}',
                ]),
            ))
        )->status,
    ];
    $missing = slack_payload(dict[
        'type' => 'button',
        'action_id' => slack_at($button, vec['action_id']),
        'value' => slack_at($button, vec['value']),
    ]);
    $missing['container'] = dict['channel_id' => 'C1'];
    $statuses[] =
        (await $bot->interactions(slack_request($secret, $at, $missing)))
            ->status;
    invariant(
        $statuses === vec[401, 401, 500, 400, 200, 400] &&
            C\count($http->sent()) === 1,
        'Slack interactions are verified before they run',
    );
    invariant(
        C\count($lines->value) === 1 &&
            Str\contains($lines->value[0], "isn't registered") &&
            Str\contains($lines->value[0], 'unknown'),
        'Slack logs interactions for unregistered actions',
    );

    $select = (
        new Slack\Select(vec[
            new Slack\Option('One', new ApproveRefund(1)),
            new Slack\Option('Two', new ApproveRefund(2)),
        ])
    )->element();
    $option = slack_at($select, vec['options', 1]);
    await $bot->interactions(slack_request(
        $secret,
        $at,
        slack_payload(
            dict[
                'type' => 'static_select',
                'action_id' => slack_at($select, vec['action_id']),
            ],
            dict['selected_option' => $option],
        ),
    ));
    $users = (new Slack\UsersSelect(new AssignTicket('T-1')))->element();
    await $bot->interactions(slack_request(
        $secret,
        $at,
        slack_payload(
            dict[
                'type' => 'users_select',
                'action_id' => slack_at($users, vec['action_id']),
            ],
            dict['selected_user' => 'U9'],
        ),
    ));
    invariant(
        Str\contains($http->sent()[1]['body'] ?? '', 'Refund 2 by U1') &&
            $http->sent()[2]['body'] ===
                '{"replace_original":true,"text":"T-1 assigned to <@U9>"}',
        'Slack menus run the picked option and pass the picked user',
    );

    $queue = new \HH\Lib\Ref(vec[]);
    $queuing = new Slack\Bot(
        $http,
        shape('signing_secret' => $secret),
        $clock,
        vec[ApproveRefund::class, AssignTicket::class],
        async $action ==> {
            $queue->value[] = $action;
        },
    );
    await $queuing->interactions(slack_request($secret, $at, $press));
    $queued = $queue->value;
    invariant(
        C\count($queued) === 1 &&
            $queued[0]['action'] === 'refund.approve' &&
            $queued[0]['options'] === shape('tries' => 3) &&
            C\count($http->sent()) === 3,
        'Slack queues actions instead of running them in the request',
    );
    $fake = Slack\Testing\FakeSlack::install($queuing);
    await $queuing->run($queued[0]['action'], $queued[0]['data']);
    $fake->assertSent(
        $post ==> $post['response'] === Slack\Response::REPLIED &&
            $post['route']->channel === 'C1' &&
            $post['message']->text->text === 'Refund 7 by U1 in T1/C1',
    );
    $failed = false;
    try {
        await $queuing->run('missing', $queued[0]['data']);
    } catch (\Illuminate\Queue\ManuallyFailedException $_) {
        $failed = true;
    }
    invariant($failed, 'Slack fails jobs for unknown actions permanently');

    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        $jobs =
            new Hacklar\JobQueue($db, null, null, Hacklar\ImmediateQueue::SYNC);
        $bot->useQueue($jobs, 'slack.actions');
        $deleted = slack_payload(dict[
            'type' => 'conversations_select',
            'action_id' => slack_at(
                (new Slack\ConversationsSelect(new AssignTicket('T-3'), ''))
                    ->element(),
                vec['action_id'],
            ),
        ]);
        $faked = Slack\Testing\FakeSlack::install($bot);
        await $bot->interactions(slack_request($secret, $at, $deleted));
        $faked->assertSentTimes(1);
        $faked->assertSent(
            $post ==> $post['response'] === Slack\Response::DELETED,
        );
    } finally {
        await $db->close();
    }
}

<<__EntryPoint>>
async function slack_test(): Awaitable<void> {
    slack_text_and_blocks();
    await slack_routes_and_install();
    await slack_interactions();
}
