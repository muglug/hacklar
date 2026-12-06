namespace Lara;

use namespace HH\Lib\Str;
final class Broadcast {
    public function __construct(private \Illuminate\Database\Connection $db) {}
    public async function publish(
        string $channel,
        string $message,
    ): Awaitable<void> {
        await \Lara\Writes::insert(
            $this->db,
            'lara_broadcasts',
            vec[dict['channel' => $channel, 'message' => $message]],
        );
    }
    public async function records(
        string $channel,
        int $after,
    ): Awaitable<vec<shape('id' => string, 'message' => string)>> {
        $rows = await $this->db->execute(
            \Lara\Sql::raw(
                'SELECT id, message FROM lara_broadcasts WHERE channel = ',
            )
                ->then(\Lara\Sql::value($channel))
                ->then(\Lara\Sql::raw(' AND id > '))
                ->then(\Lara\Sql::value($after))
                ->then(\Lara\Sql::raw(' ORDER BY id LIMIT 100')),
        );
        $events = vec[];
        foreach ($rows['rows'] as $row)
            $events[] = shape(
                'id' => (string)\Lara\Value::integer($row['id'] ?? null),
                'message' => ($row['message'] ?? null) as string,
            );
        return $events;
    }

    // EventSource reconnects with Last-Event-ID. The caller authorizes the channel.
    public async function stream(
        string $channel,
        int $after,
    ): Awaitable<\Illuminate\Http\Response> {
        $body = "retry: 1000\n\n";
        foreach (await $this->records($channel, $after) as $event) {
            $id = $event['id'];
            $message = \json_encode($event['message']);
            invariant($message is string, 'Invalid event');
            $body .= 'id: '.$id."\ndata: ".$message."\n\n";
        }
        return new \Illuminate\Http\Response(200, $body, dict[
            'Content-Type' => 'text/event-stream',
            'Cache-Control' => 'no-store',
        ]);
    }
}
