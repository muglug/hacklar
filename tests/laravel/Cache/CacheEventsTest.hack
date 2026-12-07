namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{ArrayStore, Repository, RepositoryEvent};
use type Illuminate\Cache\Events\{
    CacheEvent,
    CacheFlushed,
    CacheFlushFailed,
    CacheFlushing,
    CacheHit,
    CacheLocksFlushed,
    CacheLocksFlushFailed,
    CacheLocksFlushing,
    CacheMissed,
    ForgettingKey,
    KeyForgetFailed,
    KeyForgotten,
    KeyWriteFailed,
    KeyWritten,
    RetrievingKey,
    RetrievingManyKeys,
    WritingKey,
    WritingManyKeys,
};
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Cache/CacheEventsTest.php.
 *
 * The wildcard listener becomes a listener on a typed
 * Dispatcher<RepositoryEvent>, and an event's properties are read by
 * eventProperties() rather than by name. The failing Store doubles are
 * the recording stores of CacheRepositoryTest set to fail. get() with an
 * array of keys is many(). Repository methods are async, so each call is
 * awaited.
 *
 * Nothing is left out.
 */
final class CacheEventsTest extends TestCase {
    private vec<RepositoryEvent> $dispatchedEvents = vec[];

    public async function testHasTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertFalse(await $repository->has('foo'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );

        self::assertTrue(await $repository->has('baz'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'baz'],
        );
        $this->assertEventDispatched(
            CacheHit::class,
            dict['storeName' => 'array', 'key' => 'baz', 'value' => 'qux'],
        );

        self::assertFalse(await $repository->tags('taylor')->has('foo'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'tags' => vec['taylor'],
            ],
        );

        self::assertTrue(await $repository->tags('taylor')->has('baz'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            CacheHit::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'value' => 'qux',
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testGetTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertNull(await $repository->get('foo'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );

        self::assertSame(
            dict['foo' => null, 'bar' => null],
            await $repository->many(vec['foo', 'bar']),
        );
        $this->assertEventDispatched(
            RetrievingManyKeys::class,
            dict['storeName' => 'array', 'keys' => vec['foo', 'bar']],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict['storeName' => 'array', 'key' => 'bar'],
        );

        self::assertSame('qux', await $repository->get('baz'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'baz'],
        );
        $this->assertEventDispatched(
            CacheHit::class,
            dict['storeName' => 'array', 'key' => 'baz', 'value' => 'qux'],
        );

        self::assertNull(await $repository->tags('taylor')->get('foo'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame('qux', await $repository->tags('taylor')->get('baz'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            CacheHit::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'value' => 'qux',
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testPullTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertSame('qux', await $repository->pull('baz'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'baz'],
        );
        $this->assertEventDispatched(
            CacheHit::class,
            dict['storeName' => 'array', 'key' => 'baz', 'value' => 'qux'],
        );
        $this->assertEventDispatched(
            ForgettingKey::class,
            dict['storeName' => 'array', 'key' => 'baz'],
        );
        $this->assertEventDispatched(
            KeyForgotten::class,
            dict['storeName' => 'array', 'key' => 'baz'],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testPullTriggersEventsUsingTags(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertSame('qux', await $repository->tags('taylor')->pull('baz'));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            CacheHit::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'value' => 'qux',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            ForgettingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            KeyForgotten::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testPutTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        await $repository->put('foo', 'bar', 99);
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
            ],
        );

        await $repository->putMany(dict['foo' => 'bar', 'baz' => 'qux'], 99);
        $this->assertEventDispatched(
            WritingManyKeys::class,
            dict[
                'storeName' => 'array',
                'keys' => vec['foo', 'baz'],
                'values' => vec['bar', 'qux'],
                'seconds' => 99,
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'value' => 'qux',
                'seconds' => 99,
            ],
        );

        await $repository->tags('taylor')->put('foo', 'bar', 99);
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testAddTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertTrue(await $repository->add('foo', 'bar', 99));
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
            ],
        );

        self::assertTrue(
            await $repository->tags('taylor')->add('foo', 'bar', 99),
        );
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testForeverTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        await $repository->forever('foo', 'bar');
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => null,
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => null,
            ],
        );

        await $repository->tags('taylor')->forever('foo', 'bar');
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => null,
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => null,
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testRememberTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertSame(
            'bar',
            await $repository->remember('foo', 99, async () ==> 'bar'),
        );
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
            ],
        );

        self::assertSame(
            'bar',
            await $repository->tags('taylor')
                ->remember('foo', 99, async () ==> 'bar'),
        );
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => 99,
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testRememberForeverTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertSame(
            'bar',
            await $repository->rememberForever('foo', async () ==> 'bar'),
        );
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => null,
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => null,
            ],
        );

        self::assertSame(
            'bar',
            await $repository->tags('taylor')
                ->rememberForever('foo', async () ==> 'bar'),
        );
        $this->assertEventDispatched(
            RetrievingKey::class,
            dict['storeName' => 'array', 'key' => 'foo'],
        );
        $this->assertEventDispatched(
            CacheMissed::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            WritingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => null,
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            KeyWritten::class,
            dict[
                'storeName' => 'array',
                'key' => 'foo',
                'value' => 'bar',
                'seconds' => null,
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testForgetTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertTrue(await $repository->forget('baz'));
        $this->assertEventDispatched(
            ForgettingKey::class,
            dict['storeName' => 'array', 'key' => 'baz'],
        );
        $this->assertEventDispatched(
            KeyForgotten::class,
            dict['storeName' => 'array', 'key' => 'baz'],
        );

        self::assertTrue(await $repository->tags('taylor')->forget('baz'));
        $this->assertEventDispatched(
            ForgettingKey::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'tags' => vec['taylor'],
            ],
        );
        $this->assertEventDispatched(
            KeyForgotten::class,
            dict[
                'storeName' => 'array',
                'key' => 'baz',
                'tags' => vec['taylor'],
            ],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testForgetDoesTriggerFailedEventOnFailure(
    ): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $store = new CacheRepositoryTestStore();
        $store->forgetResults['baz'] = false;
        $repository = new Repository($store);
        $repository->setEventDispatcher($dispatcher);

        self::assertFalse(await $repository->forget('baz'));
        $this->assertEventDispatched(
            ForgettingKey::class,
            dict['key' => 'baz'],
        );
        $this->assertEventDispatched(
            KeyForgetFailed::class,
            dict['key' => 'baz'],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testFlushTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertTrue(await $repository->clear());
        $this->assertEventDispatched(
            CacheFlushing::class,
            dict['storeName' => 'array'],
        );
        $this->assertEventDispatched(
            CacheFlushed::class,
            dict['storeName' => 'array'],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testFlushLocksTriggersEvents(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();
        $repository = await $this->getRepository($dispatcher);

        self::assertTrue(await $repository->flushLocks());
        $this->assertEventDispatched(
            CacheLocksFlushing::class,
            dict['storeName' => 'array'],
        );
        $this->assertEventDispatched(
            CacheLocksFlushed::class,
            dict['storeName' => 'array'],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testFlushFailureDoesDispatchEvent(): Awaitable<void> {
        $dispatcher = $this->getDispatcher();

        // Create a store that fails to flush
        $failingStore = new CacheRepositoryTestStore();
        $failingStore->results['flush'] = false;

        $repository = new Repository($failingStore, shape('store' => 'array'));
        $repository->setEventDispatcher($dispatcher);

        self::assertFalse(await $repository->clear());
        $this->assertEventDispatched(
            CacheFlushing::class,
            dict['storeName' => 'array'],
        );
        $this->assertEventDispatched(
            CacheFlushFailed::class,
            dict['storeName' => 'array'],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    public async function testFlushLocksFailureDoesDispatchEvent(
    ): Awaitable<void> {
        $dispatcher = $this->getDispatcher();

        // Create a store that fails to flush locks
        $failingStore = new CacheRepositoryTestAddingStore();
        $failingStore->results['flushLocks'] = false;

        $repository = new Repository($failingStore, shape('store' => 'array'));
        $repository->setEventDispatcher($dispatcher);

        self::assertFalse(await $repository->flushLocks());
        $this->assertEventDispatched(
            CacheLocksFlushing::class,
            dict['storeName' => 'array'],
        );
        $this->assertEventDispatched(
            CacheLocksFlushFailed::class,
            dict['storeName' => 'array'],
        );

        self::assertSame(vec[], $this->dispatchedEvents);
    }

    private function assertEventDispatched(
        classname<nonnull> $eventClass,
        dict<string, mixed> $properties = dict[],
    ): void {
        $event = $this->dispatchedEvents[0] ?? null;
        if ($event is null) self::fail('No event was dispatched.');
        $this->dispatchedEvents = \HH\Lib\Vec\drop($this->dispatchedEvents, 1);

        self::assertInstanceOf($eventClass, $event);

        $actual = self::eventProperties($event);
        foreach ($properties as $name => $value) {
            if (!\HH\Lib\C\contains_key($actual, $name))
                self::fail('Event property ['.$name.'] does not exist.');
            self::assertEquals($value, $actual[$name]);
        }
    }

    // An event's public properties by name.
    private static function eventProperties(
        RepositoryEvent $event,
    ): dict<string, mixed> {
        if ($event is CacheEvent) {
            $properties = dict[
                'storeName' => $event->storeName,
                'key' => $event->key,
                'tags' => $event->tags,
            ];
            if ($event is CacheHit) {
                $properties['value'] = $event->value;
            } else if ($event is WritingKey) {
                $properties['value'] = $event->value;
                $properties['seconds'] = $event->seconds;
            } else if ($event is KeyWritten) {
                $properties['value'] = $event->value;
                $properties['seconds'] = $event->seconds;
            } else if ($event is KeyWriteFailed) {
                $properties['value'] = $event->value;
                $properties['seconds'] = $event->seconds;
            } else if ($event is RetrievingManyKeys) {
                $properties['keys'] = $event->keys;
            } else if ($event is WritingManyKeys) {
                $properties['keys'] = $event->keys;
                $properties['values'] = $event->values;
                $properties['seconds'] = $event->seconds;
            }
            return $properties;
        }
        if ($event is CacheFlushing) {
            return
                dict['storeName' => $event->storeName, 'tags' => $event->tags];
        }
        if ($event is CacheFlushed) {
            return
                dict['storeName' => $event->storeName, 'tags' => $event->tags];
        }
        if ($event is CacheFlushFailed) {
            return
                dict['storeName' => $event->storeName, 'tags' => $event->tags];
        }
        if ($event is CacheLocksFlushing) {
            return dict['storeName' => $event->storeName];
        }
        if ($event is CacheLocksFlushed) {
            return dict['storeName' => $event->storeName];
        }
        if ($event is CacheLocksFlushFailed) {
            return dict['storeName' => $event->storeName];
        }
        return dict['storeName' => $event->storeName];
    }

    private function getDispatcher(): Dispatcher<RepositoryEvent> {
        $this->dispatchedEvents = vec[];

        $dispatcher = new Dispatcher<RepositoryEvent>();
        $dispatcher->listen(async ($event) ==> {
            $this->dispatchedEvents[] = $event;
        });

        return $dispatcher;
    }

    private async function getRepository(
        Dispatcher<RepositoryEvent> $dispatcher,
    ): Awaitable<Repository> {
        $repository =
            new Repository(new ArrayStore(), shape('store' => 'array'));
        await $repository->put('baz', 'qux', 99);
        await $repository->tags('taylor')->put('baz', 'qux', 99);
        $repository->setEventDispatcher($dispatcher);

        return $repository;
    }
}

<<__EntryPoint>>
async function laravel_cache_cache_events_test(): Awaitable<void> {
    await (new CacheEventsTest())->run();
}
