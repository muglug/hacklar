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
                !\HH\Lib\C\contains($seen->value, 'nested'),
            'Events wait for the outermost defer',
        );
        return $inner;
    });
    invariant(
        $result === 'inner' &&
            $seen->value === vec['first', 'second', 'held', 'nested'],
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
        $failed->value &&
            \HH\Lib\Vec\drop($seen->value, 4) === vec['lost', 'after'],
        'A failed callback still dispatches its deferred events',
    );
    $subscribed = new Dispatcher<string>();
    $heard = new Ref(vec[]);
    $subscribed->subscribe($dispatcher ==> {
        $dispatcher->listen(async $event ==> {
            $heard->value[] = 'subscriber '.$event;
        });
    });
    await $subscribed->dispatch('ping');
    invariant(
        $heard->value === vec['subscriber ping'],
        'Subscribers register listeners on the dispatcher',
    );
    echo "Event dispatcher passed\n";
}
