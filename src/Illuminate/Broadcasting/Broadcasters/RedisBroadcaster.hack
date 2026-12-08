namespace Illuminate\Broadcasting\Broadcasters;

use namespace HH\Lib\{C, Str, Vec};

/**
 * Laravel's Redis broadcaster. It publishes to every channel with one Lua
 * script on a single Redis, and with PUBLISH per channel on a cluster
 * (Laravel's phpredis cluster path). The connection is a RedisManager
 * connection name.
 */
final class RedisBroadcaster extends Broadcaster {
    use UsePusherChannelConventions;

    // Create a new broadcaster instance.
    public function __construct(
        protected \Illuminate\Redis\RedisManager $redis,
        protected ?string $connection = null,
        protected string $prefix = '',
    ) {}

    // Authenticate the incoming request for a given channel.
    public async function auth(
        \Illuminate\Http\Request $request,
    ): Awaitable<mixed> {
        $name = self::channelName($request) ?? '';
        $channelName = $this->normalizeChannelName(
            $this->prefix === ''
                ? $name
                : Str\replace($name, $this->prefix, ''),
        );
        if (
            $name === '' ||
            (
                $this->isGuardedChannel($name) &&
                $this->retrieveUser($request, $channelName) is null
            )
        )
            throw self::accessDenied();
        return await $this->verifyUserCanAccessChannel($request, $channelName);
    }

    // Return the valid authentication response.
    public async function validAuthenticationResponse(
        \Illuminate\Http\Request $request,
        mixed $result,
    ): Awaitable<mixed> {
        if ($result is bool) return \json_encode($result);
        $channelName =
            $this->normalizeChannelName(self::channelName($request) ?? '');
        $user = $this->retrieveUser($request, $channelName);
        return \json_encode(dict[
            'channel_data' => dict[
                'user_id' => self::broadcastIdentifier($user),
                'user_info' => $result,
            ],
        ]);
    }

    // Broadcast the given event.
    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        if (C\is_empty($channels)) return;
        $connection = $this->redis->connection($this->connection ?? 'default');
        $socket = $payload['socket'] ?? null;
        unset($payload['socket']);
        $encoded = \json_encode(dict[
            'event' => $event,
            'data' => $payload,
            'socket' => $socket,
        ]) as string;
        $channels = $this->formatChannels($channels);
        try {
            if ($connection->isCluster()) {
                foreach ($channels as $channel)
                    await $connection->publish($channel, $encoded);
            } else {
                await $connection->request(Vec\concat(
                    vec['EVAL', $this->broadcastMultipleChannelsScript(), '0'],
                    vec[$encoded],
                    $channels,
                ));
            }
        } catch (\Hacklar\RedisCommandError $e) {
            throw new \Illuminate\Broadcasting\BroadcastException(
                'Redis error: '.$e->getMessage().'.',
            );
        }
    }

    /**
     * Get the Lua script for broadcasting to multiple channels.
     * ARGV[1] - The payload
     * ARGV[2...] - The channels
     */
    protected function broadcastMultipleChannelsScript(): string {
        return
            "for i = 2, #ARGV do\n  redis.call('publish', ARGV[i], ARGV[1])\nend";
    }

    // Format the channel array into an array of strings.
    <<__Override>>
    protected function formatChannels(vec<string> $channels): vec<string> {
        return Vec\map(
            parent::formatChannels($channels),
            $channel ==> $this->prefix.$channel,
        );
    }
}
