namespace Lara;

use namespace HH\Lib\Str;

final class Broadcast {
  public function __construct(private Database $db) {}
  public async function publish(
    string $channel,
    string $message,
  ): Awaitable<void> {
    await Writes::insert(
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
      Sql::raw('SELECT id, message FROM lara_broadcasts WHERE channel = ')
        ->then(Sql::value($channel))
        ->then(Sql::raw(' AND id > '))
        ->then(Sql::value($after))
        ->then(Sql::raw(' ORDER BY id LIMIT 100')),
    );
    $events = vec[];
    foreach ($rows['rows'] as $row)
      $events[] = shape(
        'id' => (string)Value::integer($row['id'] ?? null),
        'message' => ($row['message'] ?? null) as string,
      );
    return $events;
  }

  // EventSource reconnects with Last-Event-ID. The caller authorizes the channel.
  public async function stream(
    string $channel,
    int $after,
  ): Awaitable<Response> {
    $body = "retry: 1000\n\n";
    foreach (await $this->records($channel, $after) as $event) {
      $id = $event['id'];
      $message = \json_encode($event['message']);
      invariant($message is string, 'Invalid event');
      $body .= 'id: '.$id."\ndata: ".$message."\n\n";
    }
    return new Response(200, $body, dict[
      'Content-Type' => 'text/event-stream',
      'Cache-Control' => 'no-store',
    ]);
  }
}
