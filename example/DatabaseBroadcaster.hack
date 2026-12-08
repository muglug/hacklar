namespace App;

use namespace HH\Lib\{C, Vec};

/**
 * The example's "database" broadcast driver, registered with
 * BroadcastManager::extend(). It stores each event in lara_broadcasts
 * under the channel name without its private- or presence- prefix, for
 * GET /broadcast/{channel} and the /events stream; the socket is dropped.
 * Channel authorization follows the Redis broadcaster: the channel's
 * callback decides, and a presence channel returns the member data. When
 * browsers subscribe through a websocket server (Reverb), pass its
 * broadcaster as $sockets and it signs the authorization response.
 */
final class DatabaseBroadcaster
    extends \Illuminate\Broadcasting\Broadcasters\Broadcaster {
    use \Illuminate\Broadcasting\Broadcasters\UsePusherChannelConventions;

    public function __construct(
        private \Illuminate\Database\Connection $db,
        private ?\Illuminate\Broadcasting\Broadcasters\Broadcaster $sockets =
            null,
    ) {}

    public async function auth(
        \Illuminate\Http\Request $request,
    ): Awaitable<mixed> {
        $name = self::channelName($request) ?? '';
        $channelName = $this->normalizeChannelName($name);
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

    public async function validAuthenticationResponse(
        \Illuminate\Http\Request $request,
        mixed $result,
    ): Awaitable<mixed> {
        $sockets = $this->sockets;
        if ($sockets is nonnull)
            return
                await $sockets->validAuthenticationResponse($request, $result);
        if ($result is bool) return \json_encode($result);
        $channelName =
            $this->normalizeChannelName(self::channelName($request) ?? '');
        return \json_encode(dict[
            'channel_data' => dict[
                'user_id' => self::broadcastIdentifier(
                    $this->retrieveUser($request, $channelName),
                ),
                'user_info' => $result,
            ],
        ]);
    }

    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        unset($payload['socket']);
        $message = \json_encode(shape('event' => $event, 'data' => $payload));
        if (!($message is string))
            throw new \Illuminate\Broadcasting\BroadcastException(
                'Cannot encode broadcast as JSON',
            );
        $rows = Vec\map(
            Vec\unique(Vec\map(
                $channels,
                $channel ==> $this->normalizeChannelName($channel),
            )),
            $channel ==> dict['channel' => $channel, 'message' => $message],
        );
        if (C\is_empty($rows)) return;
        await \Hacklar\Writes::insert($this->db, 'lara_broadcasts', $rows);
    }

    // Up to 100 stored events on the channel after the given ID.
    public async function records(
        string $channel,
        int $after,
    ): Awaitable<vec<shape('id' => string, 'message' => string)>> {
        $rows = await $this->db->execute(
            \Hacklar\Sql::raw(
                'SELECT id, message FROM lara_broadcasts WHERE channel = ',
            )
                ->then(\Hacklar\Sql::value($channel))
                ->then(\Hacklar\Sql::raw(' AND id > '))
                ->then(\Hacklar\Sql::value($after))
                ->then(\Hacklar\Sql::raw(' ORDER BY id LIMIT 100')),
        );
        $events = vec[];
        foreach ($rows['rows'] as $row)
            $events[] = shape(
                'id' => (string)\Hacklar\Value::integer($row['id'] ?? null),
                'message' => ($row['message'] ?? null) as string,
            );
        return $events;
    }

    // An event stream of the channel's events; EventSource reconnects with
    // Last-Event-ID. The caller authorizes the channel.
    public async function stream(
        string $channel,
        int $after,
    ): Awaitable<\Illuminate\Http\Response> {
        $body = "retry: 1000\n\n";
        // Each stored message is one line of JSON: {"event": ..., "data": ...}.
        foreach (await $this->records($channel, $after) as $event)
            $body .= 'id: '.$event['id']."\ndata: ".$event['message']."\n\n";
        return new \Illuminate\Http\Response($body, 200, dict[
            'Content-Type' => 'text/event-stream',
            'Cache-Control' => 'no-store',
        ]);
    }
}
