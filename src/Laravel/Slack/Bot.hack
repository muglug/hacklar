namespace Laravel\Slack;

use namespace HH\Lib\{C, Dict, Str, Vec};
use namespace Laravel\Slack\_Private;
// SLACK_BOT_TOKEN, SLACK_SIGNING_SECRET, SLACK_CLIENT_ID and
// SLACK_CLIENT_SECRET.
type SlackConfig = shape(
    ?'bot_token' => string,
    ?'signing_secret' => string,
    ?'client_id' => string,
    ?'client_secret' => string,
);

type QueuedAction = shape(
    'action' => string,
    'data' => string,
    'options' => \Hacklar\JobOptions,
);

type QueueFunc = (function(\Laravel\Slack\QueuedAction): Awaitable<void>);

type Webhook =
    shape('channel_id' => string, 'channel' => string, 'url' => string);

type Installation = shape(
    'bot_token' => string,
    'bot_user_id' => string,
    'team_id' => string,
    'team_name' => string,
    'scopes' => vec<string>,
    'webhook' => \Laravel\Slack\Webhook,
);

// Posts messages, installs the app in workspaces and runs the actions behind
// buttons and menus.
final class Bot {
    private dict<string, class<\Laravel\Slack\Action>> $actions = dict[];
    private ?\Laravel\Slack\Recorder $recorder = null;

    public function __construct(
        private \Hacklar\HttpClient $http,
        private \Laravel\Slack\SlackConfig $config,
        private \Hacklar\Clock $clock,
        vec<class<\Laravel\Slack\Action>> $actions = vec[],
        private ?\Laravel\Slack\QueueFunc $queue = null,
        private ?\Illuminate\Log\Logger $logger = null,
    ) {
        $problems = vec[];
        foreach ($actions as $action) {
            $name = $action::actionName();
            $other = $this->actions[$name] ?? null;
            if ($other is nonnull && $other !== $action) {
                $problems[] = Str\format(
                    'slack: %s and %s are both named %s: give one an actionName method',
                    \HH\class_to_classname($other),
                    \HH\class_to_classname($action),
                    $name,
                );
                continue;
            }
            $this->actions[$name] = $action;
        }
        if (!C\is_empty($problems))
            throw new \InvalidArgumentException(Str\join($problems, "\n"));
    }

    public function actionNames(): keyset<string> {
        return keyset(Vec\keys($this->actions));
    }

    // Records posts and answers with the recorder instead of sending them.
    // Messages are still validated.
    public function fake(?\Laravel\Slack\Recorder $recorder): void {
        $this->recorder = $recorder;
    }

    public function record(\Laravel\Slack\Post $post): bool {
        $recorder = $this->recorder;
        if ($recorder is null) return false;
        $recorder->record($post);
        return true;
    }

    // Queues each interaction's action as a managed job, with the action's
    // jobOptions.
    public function useQueue(
        \Hacklar\JobQueue $jobs,
        string $job = 'slack.action',
    ): void {
        $jobs->manage(
            $job,
            async ($_attempt, $payload) ==> {
                list($name, $data) = self::queuedPayload($payload);
                await $this->run($name, $data);
            },
            $payload ==> {
                try {
                    list($name, $data) = self::queuedPayload($payload);
                    $stored = self::stored($data);
                    return
                        $this->decode($name, $stored['action'])->jobOptions();
                } catch (\Exception $_) {
                    return shape();
                }
            },
        );
        $this->queue = async (
            \Laravel\Slack\QueuedAction $queued,
        ): Awaitable<void> ==> {
            await $jobs->push(
                $job,
                _Private\json(
                    dict[
                        'action' => $queued['action'],
                        'data' => $queued['data'],
                    ],
                ),
            );
        };
    }

    private static function queuedPayload(string $payload): (string, string) {
        $data = _Private\decode($payload);
        $name = $data is dict<_, _> ? ($data['action'] ?? null) : null;
        $stored = $data is dict<_, _> ? ($data['data'] ?? null) : null;
        if (!($name is string) || !($stored is string))
            throw new \Illuminate\Queue\ManuallyFailedException(
                "slack: the queued Slack action doesn't decode",
            );
        return tuple($name, $stored);
    }

    public async function post(
        \Laravel\Slack\Route $route,
        \Laravel\Slack\Message $message,
    ): Awaitable<void> {
        $message->validate();
        if ($route->webhook !== '' && $route->channel !== '')
            throw new \InvalidArgumentException(
                'slack: the route has a channel and a webhook: give it one',
            );
        if ($route->webhook === '' && $route->channel === '')
            throw new \InvalidArgumentException(
                'slack: the route has no channel or webhook: set a channel or a webhook',
            );
        if (
            $this->record(
                shape(
                    'route' => $route,
                    'message' => $message,
                    'response' => null,
                ),
            )
        ) return;
        if ($route->webhook !== '') {
            await $this->postWebhook($route->webhook, $message);
        } else {
            await $this->postMessage($route, $message);
        }
        $this->logger?->log(
            \Hacklar\LogLevel::DEBUG,
            'Slack message posted',
            dict['route' => $route->toString()],
        );
    }

    private async function postMessage(
        \Laravel\Slack\Route $route,
        \Laravel\Slack\Message $message,
    ): Awaitable<void> {
        $token = $route->token !== ''
            ? $route->token
            : ($this->config['bot_token'] ?? '');
        if ($token === '')
            throw new \InvalidArgumentException(
                'slack: the route has no bot token: set SLACK_BOT_TOKEN or give the route a token',
            );
        $response = await $this->send(
            'https://slack.com/api/chat.postMessage',
            dict[
                'Authorization' => 'Bearer '.$token,
                'Content-Type' => 'application/json; charset=utf-8',
            ],
            _Private\json($message->wire('', null, $route->channel)),
            "slack: couldn't send the message to Slack",
        );
        if (!self::successful($response['status']))
            throw new \Laravel\Slack\RejectedException(
                Str\format(
                    'slack: Slack refused the message with HTTP %d',
                    $response['status'],
                ),
                $response['status'],
            );
        $reply = self::answer($response['body']);
        if (($reply['ok'] ?? false) !== true) {
            $code = $reply['error'] ?? '';
            $code = $code is string ? $code : '';
            throw new \Laravel\Slack\RejectedException(
                'slack: Slack refused the message: '.$code,
                $response['status'],
                $code,
            );
        }
    }

    private async function postWebhook(
        string $url,
        \Laravel\Slack\Message $message,
    ): Awaitable<void> {
        $response = await $this->send(
            $url,
            dict['Content-Type' => 'application/json; charset=utf-8'],
            _Private\json($message->wire()),
            "slack: couldn't send the message to Slack's webhook: no response arrived",
        );
        if (!self::successful($response['status']))
            throw new \Laravel\Slack\RejectedException(
                Str\format(
                    "slack: Slack's webhook refused the message with HTTP %d: %s",
                    $response['status'],
                    $response['body'],
                ),
                $response['status'],
            );
    }

    // Sends an interaction's answer to its response URL.
    public async function respond(
        string $responseUrl,
        string $body,
    ): Awaitable<void> {
        if ($responseUrl === '')
            throw new \RuntimeException(
                'slack: the interaction has no response URL to reply to',
            );
        $response = await $this->send(
            $responseUrl,
            dict['Content-Type' => 'application/json; charset=utf-8'],
            $body,
            "slack: couldn't send the reply to Slack: no response arrived",
        );
        if (!self::successful($response['status']))
            throw new \Laravel\Slack\RejectedException(
                Str\format(
                    'slack: Slack refused the reply with HTTP %d: %s',
                    $response['status'],
                    $response['body'],
                ),
                $response['status'],
            );
    }

    private async function send(
        string $url,
        dict<string, string> $headers,
        string $body,
        string $failure,
    ): Awaitable<\Hacklar\ClientResponse> {
        try {
            return await $this->http->request('POST', $url, $headers, $body);
        } catch (\Exception $error) {
            throw new \RuntimeException($failure, 0, $error);
        }
    }

    private static function successful(int $status): bool {
        return $status >= 200 && $status < 300;
    }

    private static function answer(string $body): dict<string, mixed> {
        $data = _Private\decode($body);
        if (!($data is dict<_, _>))
            throw new \RuntimeException("slack: Slack's answer doesn't decode");
        return Dict\map_keys($data, $key ==> (string)$key);
    }

    // The URL that asks a workspace to install the app with these bot scopes.
    // Check the state when Slack redirects back.
    public function authorizeUrl(string $state, string ...$scopes): string {
        $client = $this->config['client_id'] ?? '';
        invariant(
            $client !== '',
            "slack: authorizeUrl needs your Slack app's client ID: set SLACK_CLIENT_ID",
        );
        return 'https://slack.com/oauth/v2/authorize?'.
            self::query(vec[
                tuple('client_id', $client),
                tuple('scope', Str\join($scopes, ',')),
                tuple('state', $state),
            ]);
    }

    private static function query(vec<(string, string)> $pairs): string {
        return Str\join(
            Vec\map(
                $pairs,
                $pair ==> \urlencode($pair[0]).'='.\urlencode($pair[1]),
            ),
            '&',
        );
    }

    // Exchanges the code from Slack's redirect for the workspace's bot token.
    public async function install(
        string $code,
    ): Awaitable<\Laravel\Slack\Installation> {
        $client = $this->config['client_id'] ?? '';
        $secret = $this->config['client_secret'] ?? '';
        if ($client === '' || $secret === '')
            throw new \InvalidArgumentException(
                "slack: install needs your Slack app's credentials: set SLACK_CLIENT_ID and SLACK_CLIENT_SECRET",
            );
        $response = await $this->send(
            'https://slack.com/api/oauth.v2.access',
            dict['Content-Type' => 'application/x-www-form-urlencoded'],
            self::query(vec[
                tuple('client_id', $client),
                tuple('client_secret', $secret),
                tuple('code', $code),
            ]),
            "slack: couldn't reach Slack to install the app",
        );
        if (!self::successful($response['status']))
            throw new \Laravel\Slack\RejectedException(
                Str\format(
                    'slack: Slack refused the installation with HTTP %d',
                    $response['status'],
                ),
                $response['status'],
            );
        $answer = self::answer($response['body']);
        $text = (mixed $value, string $key) ==> {
            $found = $value is dict<_, _> ? ($value[$key] ?? '') : '';
            return $found is string ? $found : '';
        };
        if (($answer['ok'] ?? false) !== true) {
            $error = $text($answer, 'error');
            throw new \Laravel\Slack\RejectedException(
                'slack: Slack refused the installation: '.$error,
                $response['status'],
                $error,
            );
        }
        $team = $answer['team'] ?? null;
        $hook = $answer['incoming_webhook'] ?? null;
        $scope = $text($answer, 'scope');
        return shape(
            'bot_token' => $text($answer, 'access_token'),
            'bot_user_id' => $text($answer, 'bot_user_id'),
            'team_id' => $text($team, 'id'),
            'team_name' => $text($team, 'name'),
            'scopes' => $scope === '' ? vec[] : Str\split($scope, ','),
            'webhook' => shape(
                'channel_id' => $text($hook, 'channel_id'),
                'channel' => $text($hook, 'channel'),
                'url' => $text($hook, 'url'),
            ),
        );
    }

    // The Interactivity request URL handler. It verifies Slack's signature,
    // queues the action and answers at once, as Slack expects within three
    // seconds. Without a queue the action runs before the answer.
    public async function interactions(
        \Illuminate\Http\Request $request,
    ): Awaitable<\Illuminate\Http\Response> {
        $secret = $this->config['signing_secret'] ?? '';
        if ($secret === '') {
            $this->log(
                \Hacklar\LogLevel::ERROR,
                'Slack interactions need a signing secret: set SLACK_SIGNING_SECRET',
            );
            return new \Illuminate\Http\Response('Server Error', 500);
        }
        if (!$this->verify($secret, $request))
            return new \Illuminate\Http\Response(
                "The request isn't signed by Slack.",
                401,
            );
        try {
            $queued = $this->interaction($request->body);
        } catch (\Exception $_) {
            return new \Illuminate\Http\Response(
                'The Slack interaction payload is malformed.',
                400,
            );
        }
        if ($queued is nonnull) {
            try {
                $queue = $this->queue;
                if ($queue is null) {
                    await $this->run($queued['action'], $queued['data']);
                } else {
                    await $queue($queued);
                }
            } catch (\Exception $error) {
                $this->log(
                    \Hacklar\LogLevel::ERROR,
                    "the Slack action can't be queued",
                    dict[
                        'action' => $queued['action'],
                        'error' => $error->getMessage(),
                    ],
                );
                return new \Illuminate\Http\Response('Server Error', 500);
            }
        }
        return new \Illuminate\Http\Response('', 200);
    }

    private function log(
        \Hacklar\LogLevel $level,
        string $message,
        dict<string, mixed> $fields = dict[],
    ): void {
        $this->logger?->log($level, $message, $fields);
    }

    private function verify(
        string $secret,
        \Illuminate\Http\Request $request,
    ): bool {
        $stamp = $request->header('x-slack-request-timestamp') ?? '';
        if (!\HH\Lib\Regex\matches($stamp, re'/^-?[0-9]{1,18}$/D'))
            return false;
        if (\HH\Lib\Math\abs($this->clock->timestamp() - (int)$stamp) > 300)
            return false;
        $signature = $request->header('x-slack-signature') ?? '';
        if (
            !Str\starts_with($signature, 'v0=') ||
            !\HH\Lib\Regex\matches($signature, re'/^v0=[0-9a-fA-F]+$/D')
        ) return false;
        $mac = \hash_hmac('sha256', 'v0:'.$stamp.':'.$request->body, $secret);
        return \hash_equals(
            (string)$mac,
            Str\lowercase(Str\strip_prefix($signature, 'v0=')),
        ) ===
            true;
    }

    private static function form(string $body, string $field): ?string {
        $found = null;
        foreach (Str\split($body, '&') as $pair) {
            $parts = Str\split($pair, '=', 2);
            if (\urldecode($parts[0]) === $field)
                $found ??= \urldecode($parts[1] ?? '');
        }
        return $found;
    }

    private function interaction(string $body): ?\Laravel\Slack\QueuedAction {
        $payload = _Private\decode(self::form($body, 'payload') ?? '');
        if (!($payload is dict<_, _>))
            throw new \RuntimeException('slack: the payload does not decode');
        $actions = $payload['actions'] ?? null;
        if (
            ($payload['type'] ?? '') !== 'block_actions' ||
            !($actions is vec<_>) ||
            C\is_empty($actions)
        ) return null;
        $text = (mixed $value, string $key) ==> {
            $found = $value is dict<_, _> ? ($value[$key] ?? '') : '';
            return $found is string ? $found : '';
        };
        $used = $actions[0];
        $id = $text($used, 'action_id');
        if (!Str\contains($id, '#')) return null;
        list($name, $rest) = Str\split($id, '#', 2);
        if (!C\contains_key($this->actions, $name)) {
            $this->log(
                \Hacklar\LogLevel::WARNING,
                "a Slack interaction names an action that isn't registered",
                dict['action' => $name],
            );
            return null;
        }
        $type = $text($used, 'type');
        $value = $text($used, 'value');
        if ($type === 'users_select' || $type === 'conversations_select') {
            $value = $rest;
        } else if ($type === 'static_select' || $type === 'overflow') {
            $value = $text(
                $used is dict<_, _> ? ($used['selected_option'] ?? null) : null,
                'value',
            );
        }
        if ($value === '') return null;
        $container = $payload['container'] ?? null;
        $channel = $text($container, 'channel_id');
        $ts = $text($container, 'message_ts');
        if ($channel === '' || $ts === '')
            throw new \RuntimeException(
                "slack: the interaction doesn't name the message that holds the element",
            );
        $fields = \Laravel\Slack\Action::decodeFields($value);
        try {
            if ($fields is null)
                throw new \RuntimeException('the fields are not a JSON object');
            $action = $this->decode($name, $fields);
        } catch (\Exception $error) {
            $this->log(
                \Hacklar\LogLevel::WARNING,
                "a Slack interaction's action couldn't be decoded",
                dict['action' => $name, 'error' => $error->getMessage()],
            );
            return null;
        }
        $user = $payload['user'] ?? null;
        $team = $text($payload['team'] ?? null, 'id');
        if ($team === '') $team = $text($user, 'team_id');
        $interaction = new \Laravel\Slack\Interaction(
            $text($user, 'id'),
            $team,
            $channel,
            $ts,
            $text($used, 'selected_user'),
            $text($used, 'selected_conversation'),
        );
        $responseUrl = $text($payload, 'response_url');
        $data = '{"action":'.
            (C\is_empty($fields) ? '{}' : _Private\json($fields)).
            ',"interaction":'.
            _Private\json($interaction->toStored()).
            (
                $responseUrl === ''
                    ? ''
                    : ',"response_url":'._Private\json($responseUrl)
            ).
            '}';
        return shape(
            'action' => $name,
            'data' => $data,
            'options' => $action->jobOptions(),
        );
    }

    private static function stored(string $data): shape(
        'action' => dict<string, mixed>,
        'interaction' => dict<string, mixed>,
        'response_url' => string,
    ) {
        $decoded = _Private\decode($data);
        if (!($decoded is dict<_, _>))
            throw new \Illuminate\Queue\ManuallyFailedException(
                "slack: the queued action doesn't decode",
            );
        $keys = (mixed $value) ==> {
            if ($value is vec<_> && C\is_empty($value)) return dict[];
            if (!($value is dict<_, _>))
                throw new \Illuminate\Queue\ManuallyFailedException(
                    "slack: the queued action doesn't decode",
                );
            return Dict\map_keys($value, $key ==> (string)$key);
        };
        $url = $decoded['response_url'] ?? '';
        return shape(
            'action' => $keys($decoded['action'] ?? null),
            'interaction' => $keys($decoded['interaction'] ?? null),
            'response_url' => $url is string ? $url : '',
        );
    }

    // Runs a queued action: the job handler behind useQueue.
    public async function run(string $name, string $data): Awaitable<void> {
        $stored = self::stored($data);
        try {
            $action = $this->decode($name, $stored['action']);
        } catch (\Exception $error) {
            throw new \Illuminate\Queue\ManuallyFailedException(
                $error->getMessage(),
                0,
                $error,
            );
        }
        $fields = $stored['interaction'];
        $text = (string $key) ==> {
            $value = $fields[$key] ?? '';
            return $value is string ? $value : '';
        };
        await $action->handle(new \Laravel\Slack\Interaction(
            $text('user_id'),
            $text('team_id'),
            $text('channel_id'),
            $text('message_ts'),
            $text('selected_user'),
            $text('selected_conversation'),
            $stored['response_url'],
            $this,
        ));
    }

    private function decode(
        string $name,
        dict<string, mixed> $fields,
    ): \Laravel\Slack\Action {
        $class = $this->actions[$name] ?? null;
        if ($class is null)
            throw new \RuntimeException(Str\format(
                "slack: there's no action named %s: register its class with the Bot",
                $name,
            ));
        try {
            return $class::fromFields($fields);
        } catch (\Exception $error) {
            throw new \RuntimeException(
                Str\format(
                    "slack: the action %s doesn't decode; did its fields change after the message was sent? %s",
                    $name,
                    $error->getMessage(),
                ),
                0,
                $error,
            );
        }
    }
}
