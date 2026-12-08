namespace Hacklar;

// The deliveries and counts Illuminate\Queue\Queue drivers exchange with
// Hacklar\JobQueue.
type QueueJob = shape(
    'id' => string,
    'name' => string,
    'payload' => string,
    'token' => string,
    ?'attempts' => int,
    ?'queued_at' => int,
    ?'agent_id' => string,
    ?'started' => float,
);

type QueueMessage = shape(
    'id' => string,
    'name' => string,
    'payload' => string,
    'at' => int,
    ?'queued_at' => int,
    ?'offset' => int,
);

type QueueStatus =
    shape('ready' => int, 'delayed' => int, 'reserved' => int, 'failed' => int);
