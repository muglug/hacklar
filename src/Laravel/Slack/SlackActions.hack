namespace Laravel\Slack;

use namespace HH\Lib\{C, Regex, Str};
type SlackAction = shape(
    'team' => string,
    'user' => string,
    'channel' => string,
    'action' => dict<arraykey, mixed>,
    'payload' => dict<arraykey, mixed>,
);

final class SlackActions {
    private dict<string, (function(
        \Laravel\Slack\SlackAction,
    ): Awaitable<\Illuminate\Http\Response>)> $handlers = dict[];
    public function __construct(
        private string $secret,
        private \Hacklar\Clock $clock,
    ) {
        invariant($secret !== '', 'Configure a Slack signing secret');
    }
    public function on(
        string $id,
        (function(
            \Laravel\Slack\SlackAction,
        ): Awaitable<\Illuminate\Http\Response>) $handler,
    ): void {
        invariant(
            $id !== '' && !C\contains_key($this->handlers, $id),
            'Invalid or duplicate Slack action',
        );
        $this->handlers[$id] = $handler;
    }
    private static function object(string $json): mixed {
        return \json_decode($json, true, 512, \JSON_FB_HACK_ARRAYS);
    }
    private static function id(mixed $entry): string {
        $id = $entry is dict<_, _> ? ($entry['id'] ?? null) : null;
        return $id is string ? $id : '';
    }
    public async function handle(
        \Illuminate\Http\Request $r,
    ): Awaitable<\Illuminate\Http\Response> {
        $stamp = $r->headers['x-slack-request-timestamp'] ?? '';
        $given = $r->headers['x-slack-signature'] ?? '';
        if (
            !Regex\matches($stamp, re'/^[0-9]{1,12}$/D') ||
            \HH\Lib\Math\abs($this->clock->timestamp() - (int)$stamp) > 300
        ) throw new \Hacklar\HttpError(403, 'Invalid interaction signature');
        $mac = 'v0='.
            (
                \hash_hmac('sha256', 'v0:'.$stamp.':'.$r->body, $this->secret)
                    as string
            );
        if (!\hash_equals($mac, $given))
            throw new \Hacklar\HttpError(403, 'Invalid interaction signature');
        $encoded = null;
        foreach (Str\split($r->body, '&') as $field) {
            $parts = Str\split($field, '=', 2);
            if (\urldecode($parts[0]) === 'payload') {
                if ($encoded is nonnull)
                    throw
                        new \Hacklar\HttpError(422, 'Duplicate Slack payload');
                $encoded = \urldecode($parts[1] ?? '');
            }
        }
        $data = self::object($encoded ?? '');
        if (!($data is dict<_, _>) || ($data['type'] ?? '') !== 'block_actions')
            throw new \Hacklar\HttpError(422, 'Expected a Slack block action');
        $actions = $data['actions'] ?? null;
        if (!($actions is vec<_>) || C\count($actions) !== 1)
            throw new \Hacklar\HttpError(422, 'Expected one action');
        $action = $actions[0];
        if (
            !($action is dict<_, _>) ||
            !(($action['action_id'] ?? null) is string)
        )
            throw new \Hacklar\HttpError(422, 'Expected an action id');
        $handler = $this->handlers[$action['action_id'] as string] ?? null;
        if ($handler is null)
            throw new \Hacklar\HttpError(404, 'Unknown action');
        return await $handler(shape(
            'team' => self::id($data['team'] ?? null),
            'user' => self::id($data['user'] ?? null),
            'channel' => self::id($data['channel'] ?? null),
            'action' => $action,
            'payload' => $data,
        ));
    }
}
