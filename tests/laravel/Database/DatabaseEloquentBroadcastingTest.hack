namespace Hacklar\Test\Laravel\Database;

use namespace App\Models;
use namespace HH\Lib\{C, Vec};
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Broadcasting\{BroadcastEvent, Channel, PrivateChannel};
use type Illuminate\Contracts\Broadcasting\{
    Broadcaster,
    Factory as BroadcastingFactory,
    ShouldBroadcast,
};
use type Illuminate\Database\Eloquent\BroadcastableModelEventOccurred;

/**
 * Port of laravel/framework tests/Integration/Database/DatabaseEloquentBroadcastingTest.php.
 *
 * Hack-forced differences:
 * - The models are the generated EleBroadcastItem (soft deleting, with the
 *   "broadcasts" option) and subclasses overriding broadcastOn(),
 *   broadcastAs() and broadcastWith(), which return null or an empty vec
 *   for the default.
 * - Event::fake() is replaced by a recording broadcasting factory bound in
 *   the container the Broadcast facade's manager uses: the event
 *   dispatcher queues each broadcast on it.
 * - broadcastOn() returns channels; the default is the model's private
 *   channel.
 * - The default payload is the event's public properties, so it includes
 *   afterCommit beside model, connection, queue and socket.
 *
 * Added: the after-commit trait passes the model's transaction with the
 * broadcast.
 */
final class DatabaseEloquentBroadcastingTest extends TestCase {
    private ?RecordingModelBroadcasts $broadcasts = null;

    <<__Override>>
    protected function setUp(): void {
        $app = new \Illuminate\Container\Container();
        $broadcasts = new RecordingModelBroadcasts();
        $app->instance<BroadcastingFactory>($broadcasts);
        \Illuminate\Support\Facades\Facade::setFacadeApplication($app);
        \Illuminate\Support\Facades\Broadcast::swap(
            new \Illuminate\Broadcasting\BroadcastManager($app),
        );
        $this->broadcasts = $broadcasts;
    }

    <<__Override>>
    protected function tearDown(): void {
        \Illuminate\Support\Facades\Facade::clearResolvedInstances();
        \Illuminate\Support\Facades\Facade::setFacadeApplication(null);
    }

    public async function testBasicBroadcasting(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new Models\EleBroadcastItem($db);
        $model->id = 1;
        $model->name = 'Taylor';
        await $model->save();

        $event = $this->dispatched(
            $event ==> $event->model is Models\EleBroadcastItem &&
                $event->event() === 'created',
        );
        $channels = $event->broadcastOn();
        self::assertCount(1, $channels);
        self::assertSame(
            'private-App.Models.EleBroadcastItem.1',
            $channels[0]->name,
        );
        self::assertSame(
            'Taylor',
            ($event->model as Models\EleBroadcastItem)->name,
        );
    }

    public async function testChannelRouteFormatting(): Awaitable<void> {
        $db = await eloquent_database();
        self::assertSame(
            'App.Models.EleBroadcastItem.{eleBroadcastItem}',
            (new Models\EleBroadcastItem($db))->broadcastChannelRoute(),
        );
    }

    public async function testBroadcastingOnModelTrashing(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new Models\EleBroadcastItem($db);
        $model->id = 2;
        $model->name = 'Bean';
        await $model->saveQuietly();
        await $model->delete();

        $event = $this->dispatched($event ==> $event->event() === 'trashed');
        self::assertSame(
            'Bean',
            ($event->model as Models\EleBroadcastItem)->name,
        );
        self::assertSame(
            'private-App.Models.EleBroadcastItem.2',
            $event->broadcastOn()[0]->name,
        );
        // Added: the trashed model is found only through the static
        // trashed scopes.
        self::assertSame(
            1,
            await Models\EleBroadcastItem::withTrashed()->count(),
        );
        self::assertSame(
            1,
            await Models\EleBroadcastItem::onlyTrashed()->count(),
        );
        self::assertSame(
            0,
            await Models\EleBroadcastItem::withoutTrashed()->count(),
        );
    }

    public async function testBroadcastingForSpecificEventsOnly(
    ): Awaitable<void> {
        $db = await eloquent_database();
        $model = new BroadcastItemOnSpecificEventsOnly($db);
        $model->id = 3;
        $model->name = 'James';
        await $model->save();
        $event = $this->dispatched($event ==> $event->event() === 'created');
        self::assertSame(
            'private-Hacklar.Test.Laravel.Database.BroadcastItemOnSpecificEventsOnly.3',
            $event->broadcastOn()[0]->name,
        );

        $model->name = 'Graham';
        await $model->save();
        self::assertFalse(
            C\any($this->events(), $event ==> $event->event() === 'updated'),
        );
    }

    public async function testBroadcastNameDefault(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new Models\EleBroadcastItem($db);
        $model->id = 4;
        $model->name = 'Mohamed';
        await $model->save();
        $event = $this->dispatched($event ==> $event->event() === 'created');
        self::assertSame('EleBroadcastItemCreated', $event->broadcastAs());
        $broadcast = await self::handled($event);
        self::assertSame('EleBroadcastItemCreated', $broadcast[1]);
    }

    public async function testBroadcastNameCanBeDefined(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new BroadcastItemWithSpecificBroadcastName($db);
        $model->id = 5;
        $model->name = 'Nuno';
        await $model->save();
        $event = $this->dispatched($event ==> $event->event() === 'created');
        self::assertSame('foo', $event->broadcastAs());
        self::assertSame('foo', (await self::handled($event))[1]);

        $model->name = 'Dries';
        await $model->save();
        $event = $this->dispatched($event ==> $event->event() === 'updated');
        self::assertSame(
            'BroadcastItemWithSpecificBroadcastNameUpdated',
            $event->broadcastAs(),
        );
    }

    public async function testBroadcastPayloadDefault(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new Models\EleBroadcastItem($db);
        $model->id = 6;
        $model->name = 'Nuno';
        await $model->save();
        $event = $this->dispatched($event ==> $event->event() === 'created');
        self::assertNull($event->broadcastWith());
        $payload = (await self::handled($event))[2];
        foreach (vec['model', 'connection', 'queue', 'socket'] as $key)
            self::assertArrayHasKey($key, $payload);
    }

    public async function testBroadcastPayloadCanBeDefined(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new BroadcastItemWithSpecificBroadcastPayload($db);
        $model->id = 7;
        $model->name = 'Dries';
        await $model->save();
        $event = $this->dispatched($event ==> $event->event() === 'created');
        self::assertSame(dict['foo' => 'bar'], $event->broadcastWith());
        $payload = (await self::handled($event))[2];
        self::assertArrayHasKey('foo', $payload);
        self::assertArrayHasKey('socket', $payload);

        $model->name = 'Graham';
        await $model->save();
        $event = $this->dispatched($event ==> $event->event() === 'updated');
        self::assertNull($event->broadcastWith());
        self::assertArrayHasKey('model', (await self::handled($event))[2]);
    }

    public async function testWithoutBroadcasting(): Awaitable<void> {
        $db = await eloquent_database();
        $model = new Models\EleBroadcastItem($db);
        $model->id = 8;
        $model->name = 'Quiet';
        await \Illuminate\Database\Eloquent\Model::withoutBroadcasting(
            () ==> $model->save(),
        );
        self::assertCount(0, $this->events());
        self::assertTrue(\Illuminate\Database\Eloquent\Model::isBroadcasting());
    }

    public async function testAfterCommitBroadcastsWithTheTransaction(
    ): Awaitable<void> {
        $db = await eloquent_database();
        await $db->transaction(async $tx ==> {
            $model = new Models\EleBroadcastCommit($tx);
            $model->id = 1;
            $model->name = 'Later';
            await $model->save();
        });
        $recorded = ($this->broadcasts as nonnull)->queued;
        self::assertCount(1, $recorded);
        self::assertTrue($recorded[0][1]);
        self::assertTrue(
            ($recorded[0][0] as BroadcastableModelEventOccurred)->afterCommit,
        );
    }

    private function events(): vec<BroadcastableModelEventOccurred> {
        return Vec\map(
            ($this->broadcasts as nonnull)->queued,
            $queued ==> $queued[0] as BroadcastableModelEventOccurred,
        );
    }

    private function dispatched(
        (function(BroadcastableModelEventOccurred): bool) $filter,
    ): BroadcastableModelEventOccurred {
        $event = C\find($this->events(), $filter);
        self::assertNotNull($event, 'The broadcast was not dispatched');
        return $event as nonnull;
    }

    // Laravel's assertHandldedBroadcastableEvent: runs the broadcast job
    // and returns the one broadcast it sent.
    private static async function handled(
        BroadcastableModelEventOccurred $event,
    ): Awaitable<(vec<string>, string, dict<string, mixed>)> {
        $factory = new RecordingModelBroadcasts();
        await (new BroadcastEvent($event))->handle($factory);
        self::assertCount(1, $factory->broadcaster->broadcasts);
        self::assertSame(vec[null], $factory->requested);
        return $factory->broadcaster->broadcasts[0];
    }
}

final class RecordingModelBroadcaster implements Broadcaster {
    public vec<(vec<string>, string, dict<string, mixed>)> $broadcasts = vec[];

    public async function auth(
        \Illuminate\Http\Request $_request,
    ): Awaitable<mixed> {
        return null;
    }

    public async function validAuthenticationResponse(
        \Illuminate\Http\Request $_request,
        mixed $_result,
    ): Awaitable<mixed> {
        return null;
    }

    public async function broadcast(
        vec<string> $channels,
        string $event,
        dict<string, mixed> $payload = dict[],
    ): Awaitable<void> {
        $this->broadcasts[] = tuple($channels, $event, $payload);
    }
}

// Records the queued broadcasts, with whether each waits for a
// transaction, and the connections the broadcast job asks for.
final class RecordingModelBroadcasts implements BroadcastingFactory {
    public vec<(ShouldBroadcast, bool)> $queued = vec[];
    public vec<?string> $requested = vec[];
    public RecordingModelBroadcaster $broadcaster;

    public function __construct() {
        $this->broadcaster = new RecordingModelBroadcaster();
    }

    public function connection(?string $name = null): Broadcaster {
        $this->requested[] = $name;
        return $this->broadcaster;
    }

    public async function queue(
        ShouldBroadcast $event,
        ?\Hacklar\Transaction $transaction = null,
    ): Awaitable<void> {
        $this->queued[] = tuple($event, $transaction is nonnull);
    }
}

final class BroadcastItemOnSpecificEventsOnly extends Models\EleBroadcastItem {
    <<__Override>>
    public function broadcastOn(string $event): vec<Channel> {
        return $event === 'created' ? vec[new PrivateChannel($this)] : vec[];
    }
}

final class BroadcastItemWithSpecificBroadcastName
    extends Models\EleBroadcastItem {
    <<__Override>>
    public function broadcastAs(string $event): ?string {
        return $event === 'created' ? 'foo' : null;
    }
}

final class BroadcastItemWithSpecificBroadcastPayload
    extends Models\EleBroadcastItem {
    <<__Override>>
    public function broadcastWith(string $event): ?dict<string, mixed> {
        return $event === 'created' ? dict['foo' => 'bar'] : null;
    }
}

<<__EntryPoint>>
async function laravel_database_eloquent_broadcasting_test(): Awaitable<void> {
    await (new DatabaseEloquentBroadcastingTest())->run();
}
