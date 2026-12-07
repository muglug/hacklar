namespace Hacklar\Test;

use namespace HH\Lib\C;
use namespace Hacklar;
use type HH\Lib\Ref;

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
        $published = new Ref<vec<Hacklar\BroadcastMessage>>(vec[]);
        $broadcasts = new Hacklar\EventBroadcasts($queue, async $message ==> {
            if ($message['event'] === 'rejected')
                throw new Hacklar\BroadcastRejected(403);
            $published->value[] = $message;
        });
        $broadcasts->register();

        $events = new \Illuminate\Events\Dispatcher<string>();
        $ordinary = new Ref<vec<string>>(vec[]);
        $events->listen(async $event ==> {
            $ordinary->value[] = $event;
        });
        $broadcasts->listen($events, test_broadcast_message<>);
        await $db->transaction(async $tx ==> {
            await $events->dispatch('order.shipped', $tx);
            invariant(
                C\is_empty($published->value),
                'Queued broadcasts wait for the worker',
            );
        });
        $handled = await $queue->workOne();
        invariant(
            $ordinary->value === vec['order.shipped'] &&
                $handled &&
                $published->value ===
                    vec[test_broadcast_message('order.shipped')],
            'The committed event runs ordinary listeners and publishes from the queue',
        );

        try {
            await $db->transaction(async $tx ==> {
                await $events->dispatch('rolled-back', $tx);
                await $broadcasts->sendNow(
                    test_broadcast_message('rolled-back-now'),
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
        $handled = await $queue->workOne();
        invariant(
            !$handled && C\count($published->value) === 1,
            'Rollback suppresses both queued and immediate broadcasts',
        );

        $request = new \Illuminate\Http\Request(
            'POST',
            '/orders',
            '',
            dict['x-socket-id' => '123.456'],
        );
        await $db->transaction(async $tx ==> {
            await $broadcasts->sendNow(
                Hacklar\EventBroadcasts::toOthers(
                    $request,
                    test_broadcast_message('progress'),
                ),
                $tx,
            );
            invariant(
                C\count($published->value) === 1,
                'Synchronous publish still waits for commit',
            );
        });
        $progress = C\lastx($published->value);
        invariant(
            $progress['event'] === 'progress' &&
                ($progress['except_socket'] ?? null) === '123.456',
            'Echo can exclude the request socket',
        );

        $immediate = new \Illuminate\Events\Dispatcher<string>();
        $broadcasts->listen($immediate, test_broadcast_message<>, true);
        $immediate->listen(async $event ==> {
            $ordinary->value[] = $event;
        });
        try {
            await $immediate->dispatch('rejected');
            invariant_violation('Expected the broadcaster to reject the event');
        } catch (Hacklar\BroadcastRejected $error) {
            invariant(
                $error->status === 403,
                'The provider status is preserved',
            );
        }
        invariant(
            C\lastx($ordinary->value) !== 'rejected',
            'A broadcast failure stops ordinary listeners',
        );

        $fake = new Hacklar\Testing\FakeBroadcasts($broadcasts);
        await $db->transaction(async $tx ==> {
            await $events->dispatch('fake.event', $tx);
            $fake->assertNothingBroadcasted();
        });
        $fake->assertBroadcasted('fake.event', $message ==> {
            return $message['channels'] === vec['private-orders'] &&
                ($message['payload']['tracking'] ?? null) === 'T123';
        });
        $fake->assertBroadcastedTimes('fake.event', 1);
        $handled = await $queue->workOne();
        invariant(
            !$handled && C\lastx($ordinary->value) === 'fake.event',
            'Broadcast fakes leave ordinary application events intact',
        );
    } finally {
        await $db->close();
    }
}

function test_broadcast_message(string $name): Hacklar\BroadcastMessage {
    return shape(
        'channels' => vec['private-orders'],
        'event' => $name,
        'payload' => dict['tracking' => 'T123'],
    );
}
