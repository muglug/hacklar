namespace Hacklar\Test;

use type HH\Lib\Ref;
use type Illuminate\Events\Dispatcher;

<<__EntryPoint>>
async function event_dispatcher_test(): Awaitable<void> {
    $events = new Dispatcher<string>();
    invariant(
        !$events->hasListeners() &&
            $events->getListeners() === vec[] &&
            $events->getRawListeners() === vec[],
        'A new dispatcher has no listeners',
    );
    $seen = new Ref(vec[]);
    $events->listen(async $event ==> {
        $seen->value[] = $event;
    });
    $events->onBroadcast(async ($_event, $_tx) ==> {});
    invariant(
        $events->hasListeners() &&
            \HH\Lib\C\count($events->getListeners()) === 2 &&
            \HH\Lib\C\count($events->getRawListeners()) === 1,
        'Listeners and broadcasts are reported',
    );

    $events->push('first');
    $events->push('second');
    invariant($seen->value === vec[], 'Pushed events wait for flush');
    await $events->flush();
    invariant($seen->value === vec['first', 'second'], 'Flush dispatches');
    $events->push('dropped');
    $events->forgetPushed();
    await $events->flush();
    invariant($seen->value === vec['first', 'second'], 'forgetPushed');

    $result = await $events->defer(async () ==> {
        await $events->dispatch('held');
        $inner = await $events->defer(async () ==> {
            await $events->dispatch('nested');
            return 'inner';
        });
        invariant(
            !\HH\Lib\C\contains($seen->value, 'held') &&
                \HH\Lib\C\contains($seen->value, 'nested'),
            'A nested defer dispatches its events when it returns',
        );
        return $inner;
    });
    invariant(
        $result === 'inner' &&
            $seen->value === vec['first', 'second', 'nested', 'held'],
        'Deferred events dispatch after the callback',
    );
    $failed = new Ref(false);
    try {
        await $events->defer(async () ==> {
            await $events->dispatch('lost');
            throw new \RuntimeException('stop');
        });
    } catch (\RuntimeException $_) {
        $failed->value = true;
    }
    await $events->dispatch('after');
    invariant(
        $failed->value && \HH\Lib\Vec\drop($seen->value, 4) === vec['after'],
        'A failed callback drops its deferred events, as in Laravel',
    );
    $subscribed = new Dispatcher<string>();
    $heard = new Ref(vec[]);
    $subscribed->subscribe($dispatcher ==> {
        $dispatcher->listen(async $event ==> {
            $heard->value[] = 'subscriber '.$event;
        });
        return vec[];
    });
    await $subscribed->dispatch('ping');
    invariant(
        $heard->value === vec['subscriber ping'],
        'Subscribers register listeners on the dispatcher',
    );

    $dropped = new Ref(vec[]);
    $inner = new Dispatcher<string>();
    $null = new \Illuminate\Events\NullDispatcher($inner);
    $null->listen(async $event ==> {
        $dropped->value[] = $event;
        return 'heard';
    });
    $null->push('pushed');
    $nullResponses = await $null->dispatch('dropped');
    $nullHalted = await $null->until('dropped');
    $droppedBefore = $dropped->value;
    $innerResponses = await $inner->dispatch('direct');
    invariant(
        $inner->hasListeners() &&
            $null->hasListeners() &&
            $nullResponses is null &&
            $nullHalted is null &&
            $droppedBefore === vec[] &&
            $innerResponses === vec['heard'],
        'A NullDispatcher drops events and forwards listeners',
    );

    $halted = new Dispatcher<string>();
    $halted->listen(async $event ==> $event);
    $held = await $halted->defer(async () ==> await $halted->until('held'));
    invariant($held is null, 'A deferred until() returns null');

    $db = await \Illuminate\Database\Connectors\SQLiteConnector::connect(
        ':memory:',
    );
    $committed = new Dispatcher<EventDispatcherCommitEvent>();
    $heardCommit = new Ref(vec[]);
    $committed->listen(async $event ==> {
        $heardCommit->value[] = $event->name;
    });
    await $committed->dispatch(new EventDispatcherCommitEvent('outside'));
    await $db->transaction(async $tx ==> {
        $responses = await $committed->dispatch(
            new EventDispatcherCommitEvent('tx'),
            $tx,
        );
        invariant(
            $responses is null && $heardCommit->value === vec['outside'],
            'ShouldDispatchAfterCommit events wait for the commit',
        );
    });
    $committed->setTransactionManagerResolver(() ==> $db->currentTransaction());
    try {
        await $db->transaction(async $_tx ==> {
            await $committed->dispatch(
                new EventDispatcherCommitEvent('rolled back'),
            );
            throw new \RuntimeException('rollback');
        });
    } catch (\RuntimeException $_) {
    }
    await $db->transaction(async $_tx ==> {
        await $committed->dispatch(new EventDispatcherCommitEvent('resolved'));
        invariant(
            $heardCommit->value === vec['outside', 'tx'],
            'The resolver supplies the current transaction',
        );
    });
    invariant(
        $heardCommit->value === vec['outside', 'tx', 'resolved'],
        'Committed events reach their listeners; rolled back ones do not',
    );
    echo "Event dispatcher passed\n";
}

final class EventDispatcherCommitEvent
    implements \Illuminate\Contracts\Events\ShouldDispatchAfterCommit {
    public function __construct(public string $name) {}
}
