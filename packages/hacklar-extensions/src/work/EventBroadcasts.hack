namespace Hacklar;

use namespace HH\Lib\{C, Str, Vec};
type BroadcastMessage = shape(
    'channels' => vec<string>,
    'event' => string,
    'payload' => dict<arraykey, mixed>,
    ?'except_socket' => string,
);

final class EventBroadcasts {
    const string JOB = 'broadcast.event';
    private ?(function(\Hacklar\BroadcastMessage): void) $capture = null;

    public function __construct(
        private \Hacklar\JobQueue $queue,
        private (function(\Hacklar\BroadcastMessage): Awaitable<void>) $publish,
    ) {}

    public function register(): void {
        $this->queue->register(self::JOB, async $encoded ==> {
            try {
                $message = self::decode(
                    \json_decode($encoded, true, 512, \JSON_FB_HACK_ARRAYS),
                );
                self::validate($message);
            } catch (\Throwable $_) {
                throw
                    new \Hacklar\InvalidJobPayload('Invalid queued broadcast');
            }
            try {
                await ($this->publish)($message);
            } catch (\Hacklar\BroadcastRejected $error) {
                if (
                    $error->status >= 400 &&
                    $error->status < 500 &&
                    $error->status !== 408 &&
                    $error->status !== 429
                )
                    throw new \Hacklar\FailJob($error->getMessage(), 0, $error);
                throw $error;
            }
        });
    }

    public function listen<T>(
        \Illuminate\Events\Dispatcher<T> $events,
        (function(T): ?\Hacklar\BroadcastMessage) $describe,
        bool $immediate = false,
    ): void {
        $events->onBroadcast(async ($event, $tx) ==> {
            $message = $describe($event);
            if ($message is null) return;
            if ($immediate) await $this->sendNow($message, $tx);
            else await $this->send($message, $tx);
        });
    }

    public async function send(
        \Hacklar\BroadcastMessage $message,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<void> {
        self::validate($message);
        $encoded = \json_encode($message);
        if (!($encoded is string))
            throw new \Hacklar\InvalidJobPayload(
                'Cannot encode broadcast as JSON',
            );
        if ($this->capture($message, $tx)) return;
        if ($tx is null) await $this->queue->push(self::JOB, $encoded);
        else await $this->queue->enqueue($tx, self::JOB, $encoded, \time());
    }

    public async function sendNow(
        \Hacklar\BroadcastMessage $message,
        ?\Hacklar\Transaction $tx = null,
    ): Awaitable<void> {
        self::validate($message);
        if ($this->capture($message, $tx)) return;
        $publish = () ==> ($this->publish)($message);
        if ($tx is null) await $publish();
        else $tx->afterCommit($publish);
    }

    public static function toOthers(
        \Illuminate\Http\Request $request,
        \Hacklar\BroadcastMessage $message,
    ): \Hacklar\BroadcastMessage {
        $socket = $request->headers['x-socket-id'] ?? '';
        if (
            \Illuminate\Broadcasting\Broadcasters\PusherBroadcaster::validSocket(
                $socket,
            )
        )
            $message['except_socket'] = $socket;
        return $message;
    }

    public function intercept(
        (function(\Hacklar\BroadcastMessage): void) $capture,
    ): void {
        invariant(
            $this->capture is null,
            'Broadcasts already have an interceptor',
        );
        $this->capture = $capture;
    }

    private function capture(
        \Hacklar\BroadcastMessage $message,
        ?\Hacklar\Transaction $tx,
    ): bool {
        $capture = $this->capture;
        if ($capture is null) return false;
        if ($tx is null) $capture($message);
        else
            $tx->afterCommit(async () ==> {
                $capture($message);
            });
        return true;
    }

    private static function decode(mixed $decoded): \Hacklar\BroadcastMessage {
        $raw = $decoded as dict<_, _>;
        $message = shape(
            'channels' => Vec\map(
                ($raw['channels'] ?? null) as vec<_>,
                $channel ==> $channel as string,
            ),
            'event' => ($raw['event'] ?? null) as string,
            'payload' => ($raw['payload'] ?? null) as dict<_, _>,
        );
        if (C\contains_key($raw, 'except_socket'))
            $message['except_socket'] = $raw['except_socket'] as string;
        return $message;
    }

    private static function validate(\Hacklar\BroadcastMessage $message): void {
        $channels = $message['channels'];
        invariant(
            !C\is_empty($channels) &&
                C\count($channels) <= 100 &&
                C\every(
                    $channels,
                    \Illuminate\Broadcasting\Broadcasters\PusherBroadcaster::validChannel<>,
                ),
            'Invalid broadcast channels',
        );
        $event = $message['event'];
        invariant(
            $event !== '' && Str\length($event) <= 200,
            'Invalid broadcast event',
        );
        $except = $message['except_socket'] ?? null;
        invariant(
            $except is null ||
                \Illuminate\Broadcasting\Broadcasters\PusherBroadcaster::validSocket(
                    $except,
                ),
            'Invalid socket id',
        );
    }
}
