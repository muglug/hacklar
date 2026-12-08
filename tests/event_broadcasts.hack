namespace Hacklar\Test;

use namespace HH\Lib\C;
use namespace Hacklar;
use type Illuminate\Broadcasting\{BroadcastException, PrivateChannel};

type RecordedBroadcast = shape(
    'channels' => vec<string>,
    'event' => string,
    'payload' => dict<string, mixed>,
);

final class RecordingBroadcaster
    extends \Illuminate\Broadcasting\Broadcasters\Broadcaster {
    public vec<RecordedBroadcast> $sent = vec[];

    public async function auth(
        \Illuminate\Http\Request $_request,
    ): Awaitable<mixed> {
        return null;
    }

    public async function validAuthenticationResponse(
        \Illuminate\Http\Request $_request,
        mixed $result,
    ): Awaitable<mixed> {
        return $result;
    }

    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        if ($event === 'rejected')
            throw new BroadcastException('Rejected by the provider', 403);
        $this->sent[] = shape(
            'channels' => $channels,
            'event' => $event,
            'payload' => $payload,
        );
    }
}

/* HAKANA_IGNORE[MissingFinalOrAbstract] The immediate fixture extends it. */
class OrderBroadcast
    implements
        \Illuminate\Contracts\Broadcasting\ShouldBroadcast,
        \HackCompat\Broadcasting\HasBroadcastName,
        \HackCompat\Broadcasting\HasBroadcastPayload {
    use \Illuminate\Broadcasting\InteractsWithSockets;

    public function __construct(public string $name) {}

    public function broadcastOn(): vec<\Illuminate\Broadcasting\Channel> {
        return vec[new PrivateChannel('orders')];
    }

    public function broadcastAs(): string {
        return $this->name;
    }

    public function broadcastWith(): ?dict<string, mixed> {
        return dict['tracking' => 'T123'];
    }
}

final class ImmediateOrderBroadcast
    extends OrderBroadcast
    implements \Illuminate\Contracts\Broadcasting\ShouldBroadcastNow {}

<<__EntryPoint>>
async function event_broadcast_tests(): Awaitable<void> {
    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    try {
        await \Illuminate\Database\Migrations\Migrator::run(
            $db,
            \App\migrations(),
        );
        $queue = new Hacklar\JobQueue($db);
        $services = new \Illuminate\Container\Container();
        $bus = new \Illuminate\Bus\Dispatcher(
            ($_, $_) ==> $queue,
            null,
            $services,
        );
        $services->instance<\Illuminate\Contracts\Bus\QueueingDispatcher>($bus);
        $recorder = new RecordingBroadcaster();
        $manager = new \Illuminate\Broadcasting\BroadcastManager(
            $services,
            shape(
                'default' => 'recording',
                'connections' => dict[
                    'recording' => shape('driver' => 'recording'),
                ],
            ),
        );
        $manager->extend('recording', ($_, $_) ==> $recorder);
        $services->instance<\Illuminate\Contracts\Broadcasting\Factory>(
            $manager,
        );
        \Illuminate\Broadcasting\BroadcastEvent::register(
            $queue,
            () ==> $manager,
        );

        $events = new \Illuminate\Events\Dispatcher<OrderBroadcast>($services);
        $ordinary = new \HH\Lib\Ref<vec<string>>(vec[]);
        $events->listen(async $event ==> {
            $ordinary->value[] = $event->name;
        });
        await $db->transaction(async $tx ==> {
            await $events->dispatch(new OrderBroadcast('order.shipped'), $tx);
            $worked = await $queue->workOne();
            invariant(
                C\is_empty($recorder->sent) && !$worked,
                'Queued broadcasts wait for the commit and the worker',
            );
        });
        invariant(await $queue->workOne(), 'The committed broadcast is queued');
        invariant(
            $ordinary->value === vec['order.shipped'] &&
                $recorder->sent ===
                    vec[shape(
                        'channels' => vec['private-orders'],
                        'event' => 'order.shipped',
                        'payload' =>
                            dict['tracking' => 'T123', 'socket' => null],
                    )],
            'The committed event runs ordinary listeners and publishes from the queue',
        );

        try {
            await $db->transaction(async $tx ==> {
                await $events->dispatch(new OrderBroadcast('rolled-back'), $tx);
                await $events->dispatch(
                    new ImmediateOrderBroadcast('rolled-back-now'),
                    $tx,
                );
                throw new \RuntimeException('Rollback');
            });
        } catch (\RuntimeException $error) {
            invariant(
                $error->getMessage() === 'Rollback',
                'Expected a fixture rollback',
            );
        }
        invariant(
            !await $queue->workOne() && C\count($recorder->sent) === 1,
            'Rollback suppresses both queued and immediate broadcasts',
        );

        $request = new \Illuminate\Http\Request(
            'POST',
            '/orders',
            '',
            dict['x-socket-id' => '123.456'],
        );
        await $db->transaction(async $tx ==> {
            await $events->dispatch(
                (new ImmediateOrderBroadcast('progress'))
                    ->dontBroadcastToCurrentUser($request),
                $tx,
            );
            invariant(
                C\count($recorder->sent) === 1,
                'Synchronous publish still waits for commit',
            );
        });
        $progress = C\lastx($recorder->sent);
        invariant(
            $progress['event'] === 'progress' &&
                ($progress['payload']['socket'] ?? null) === '123.456',
            'Echo can exclude the request socket',
        );

        try {
            await $events->dispatch(new ImmediateOrderBroadcast('rejected'));
            invariant_violation('Expected the broadcaster to reject the event');
        } catch (BroadcastException $error) {
            invariant(
                $error->getCode() === 403,
                'The provider status is preserved',
            );
        }
        invariant(
            C\lastx($ordinary->value) !== 'rejected',
            'A broadcast failure stops ordinary listeners',
        );

        await $events->dispatch(new OrderBroadcast('rejected'));
        await expect_job_failure<\Illuminate\Queue\ManuallyFailedException>(
            $queue,
        );
        $failed = await $queue->failed();
        $retried = await $queue->workOne();
        invariant(
            C\count($failed) === 1 && !$retried,
            'A queued broadcast the provider rejects with a 4xx fails without retry',
        );

        $fake =
            new \Illuminate\Support\Testing\Fakes\EventFake<OrderBroadcast>();
        await $fake->dispatch(new OrderBroadcast('fake.event'));
        $worked = await $queue->workOne();
        invariant(
            C\count($fake->recorded()) === 1 &&
                C\count($recorder->sent) === 2 &&
                !$worked,
            'A faked dispatcher records the event without broadcasting it',
        );
    } finally {
        await $db->close();
    }
}
