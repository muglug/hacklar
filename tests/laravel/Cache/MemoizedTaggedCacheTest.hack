namespace Hacklar\Test\Laravel\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\{CacheManager, RepositoryEvent};
use type Illuminate\Cache\Events\{
    CacheEvent,
    CacheFlushed,
    CacheFlushing,
    CacheMissed,
    RetrievingKey,
};
use type Illuminate\Container\Container;
use type Illuminate\Events\Dispatcher;

/**
 * Port of laravel/framework tests/Integration/Cache/MemoizedTaggedCacheTest.php.
 *
 * The Cache facade over a Redis default store becomes a CacheManager whose
 * default store is an array store (taggable, like Redis), so values come
 * back with their own types rather than Redis' strings, and flushing the
 * live tags changes the array store's tag namespace (see
 * test_it_can_flush_memoized_values_with_tags). Repository calls
 * are async and awaited. The event cases listen on a typed dispatcher
 * given to the manager.
 * test_put_supports_an_array_of_values puts the values with putMany() and
 * reads them with many(): put() and get() take one key here.
 * test_it_resolves_defaults_when_retrieving_multiple_tagged_values passes
 * the default as a value rather than a closure.
 * Left out: test_tagged_memoized_cache_uses_prefixes and
 * test_memoized_keys_are_prefixed_with_tags (Laravel's setPrefix() on a
 * repository forwards to the store through __call),
 * test_it_forwards_methods_supported_by_the_tagged_cache (__call
 * forwarding), and test_it_supports_enum_keys (keys are strings). The
 * numeric-key cases use string keys "10" and "20".
 */
final class MemoizedTaggedCacheTest extends TestCase {
    private ?CacheManager $manager = null;
    private vec<RepositoryEvent> $events = vec[];

    <<__Override>>
    protected function setUp(): void {
        $this->events = vec[];
        $events = new Dispatcher<RepositoryEvent>();
        $events->listen(async $event ==> {
            $this->events[] = $event;
            return null;
        });
        $this->manager = new CacheManager(
            new Container(),
            shape(
                'default' => 'array',
                'stores' => dict[
                    'array' => shape('driver' => 'array'),
                    'file' => shape(
                        'driver' => 'file',
                        'path' => (string)\sys_get_temp_dir(),
                    ),
                ],
            ),
            $events,
        );
    }

    private function cache(): CacheManager {
        return $this->manager as nonnull;
    }

    public async function test_it_can_memoize_with_tags_when_retrieving_single_value(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo', 'bar'])->put('name', 'Tim', 60);
        self::assertSame(
            'Tim',
            await $cache->store()->tags(vec['foo', 'bar'])->get('name'),
        );
        self::assertSame(
            'Tim',
            await $cache->memo()->tags(vec['foo', 'bar'])->get('name'),
        );

        await $cache->store()
            ->tags(vec['foo', 'bar'])
            ->put('name', 'Taylor', 60);
        self::assertSame(
            'Taylor',
            await $cache->store()->tags(vec['foo', 'bar'])->get('name'),
        );
        self::assertSame(
            'Tim',
            await $cache->memo()->tags(vec['foo', 'bar'])->get('name'),
        );
    }

    public async function test_it_can_memoize_with_tags_when_retrieving_multiple_values(
    ): Awaitable<void> {
        $cache = $this->cache();
        $tags = vec['foo', 'bar'];
        await $cache->store()->tags($tags)->put('name.0', 'Tim', 60);
        await $cache->store()->tags($tags)->put('name.1', 'Taylor', 60);
        $keys = vec['name.0', 'name.1'];
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $cache->store()->tags($tags)->getMultiple($keys),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $cache->memo()->tags($tags)->getMultiple($keys),
        );

        await $cache->store()->tags($tags)->put('name.0', 'MacDonald', 60);
        await $cache->store()->tags($tags)->put('name.1', 'Otwell', 60);
        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $cache->store()->tags($tags)->getMultiple($keys),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $cache->memo()->tags($tags)->getMultiple($keys),
        );
    }

    public async function test_it_can_flush_memoized_values_with_tags(
    ): Awaitable<void> {
        $cache = $this->cache();
        $tags = vec['foo', 'bar'];
        $keys = vec['name.0', 'name.1'];
        await $cache->store()->tags($tags)->put('name.0', 'Tim', 60);
        await $cache->store()->tags($tags)->put('name.1', 'Taylor', 60);
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $cache->memo()->tags($tags)->getMultiple($keys),
        );

        await $cache->store()->tags($tags)->flush();
        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $cache->store()->tags($tags)->getMultiple($keys),
        );
        // Laravel's Redis tags keep one namespace, so the memo still holds
        // the old values here; the array store's flush gives the tags new
        // identifiers, so the memoized keys change and read the store.
        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $cache->memo()->tags($tags)->getMultiple($keys),
        );

        await $cache->memo()->tags($tags)->flush();
        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $cache->memo()->tags($tags)->getMultiple($keys),
        );
    }

    public async function test_flushing_tags_forgets_values_memoized_by_overlapping_tag_sets(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('name', 'Tim', 60);
        await $cache->store()
            ->tags(vec['foo', 'bar'])
            ->put('name', 'Taylor', 60);
        $foo = $cache->memo()->tags(vec['foo']);
        $fooAndBar = $cache->memo()->tags(vec['foo', 'bar']);
        self::assertSame('Tim', await $foo->get('name'));
        self::assertSame('Taylor', await $fooAndBar->get('name'));

        await $foo->flush();

        self::assertNull(await $fooAndBar->get('name'));
    }

    public async function test_it_can_forget_memoized_values_with_tags(
    ): Awaitable<void> {
        $cache = $this->cache();
        $tags = vec['foo', 'bar'];
        await $cache->store()->tags($tags)->put('name', 'Tim', 60);
        self::assertSame('Tim', await $cache->memo()->tags($tags)->get('name'));

        await $cache->memo()->tags($tags)->forget('name');

        self::assertNull(await $cache->store()->tags($tags)->get('name'));
        self::assertNull(await $cache->memo()->tags($tags)->get('name'));
    }

    public async function test_it_can_increment_and_decrement_memoized_values_with_tags(
    ): Awaitable<void> {
        $cache = $this->cache();
        $tags = vec['foo', 'bar'];
        await $cache->store()->tags($tags)->put('count', 1, 60);
        self::assertSame(1, await $cache->memo()->tags($tags)->get('count'));

        await $cache->memo()->tags($tags)->increment('count');
        self::assertSame(2, await $cache->store()->tags($tags)->get('count'));
        self::assertSame(2, await $cache->memo()->tags($tags)->get('count'));

        await $cache->memo()->tags($tags)->decrement('count');
        self::assertSame(1, await $cache->store()->tags($tags)->get('count'));
        self::assertSame(1, await $cache->memo()->tags($tags)->get('count'));
    }

    public async function test_put_many_for_tagged_memo_driver(
    ): Awaitable<void> {
        $cache = $this->cache();
        $tags = vec['foo', 'bar'];
        $keys = vec['name.0', 'name.1'];
        await $cache->memo()
            ->tags($tags)
            ->putMany(dict['name.0' => 'Tim', 'name.1' => 'Taylor'], 60);
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $cache->memo()->tags($tags)->getMultiple($keys),
        );

        await $cache->memo()
            ->tags($tags)
            ->putMany(dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'], 60);
        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $cache->store()->tags($tags)->getMultiple($keys),
        );
        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $cache->memo()->tags($tags)->getMultiple($keys),
        );
    }

    public async function test_put_forgets_memoized_value(): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('name', 'Tim', 60);
        await $cache->memo()->tags(vec['foo'])->get('name');
        await $cache->memo()->tags(vec['foo'])->put('name', 'Taylor', 60);
        self::assertSame(
            'Taylor',
            await $cache->memo()->tags(vec['foo'])->get('name'),
        );
    }

    public async function test_put_supports_an_array_of_values(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->memo()
            ->tags(vec['foo'])
            ->putMany(dict['first' => 'Tim', 'last' => 'MacDonald'], 60);
        self::assertSame(
            dict['first' => 'Tim', 'last' => 'MacDonald'],
            await $cache->memo()->tags(vec['foo'])->many(vec['first', 'last']),
        );
    }

    public function test_error_thrown_when_tags_not_supported(): void {
        self::assertThrows(
            \BadMethodCallException::class,
            () ==> $this->cache()->memo('file')->tags(vec['foo', 'bar']),
            'This cache store does not support tagging.',
        );
    }

    public async function test_it_keeps_memoized_values_isolated_between_tag_sets(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('name', 'Foo', 60);
        await $cache->store()->tags(vec['bar'])->put('name', 'Bar', 60);
        self::assertSame(
            'Foo',
            await $cache->memo()->tags(vec['foo'])->get('name'),
        );
        self::assertSame(
            'Bar',
            await $cache->memo()->tags(vec['bar'])->get('name'),
        );
    }

    public async function test_scalar_and_array_tag_names_share_the_same_memoized_cache(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('name', 'Foo', 60);
        self::assertSame('Foo', await $cache->memo()->tags('foo')->get('name'));
        await $cache->store()->tags(vec['foo'])->put('name', 'Bar', 60);
        self::assertSame(
            'Foo',
            await $cache->memo()->tags(vec['foo'])->get('name'),
        );
    }

    public async function test_it_flushes_tagged_memoized_values_when_the_store_is_flushed(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('name', 'Foo', 60);
        await $cache->memo()->tags(vec['foo'])->get('name');
        await $cache->memo()->flush();
        self::assertNull(await $cache->memo()->tags(vec['foo'])->get('name'));
    }

    public async function test_it_resolves_defaults_when_retrieving_multiple_tagged_values(
    ): Awaitable<void> {
        $cache = $this->cache();
        self::assertSame(
            dict['missing' => 'fallback'],
            await $cache->memo()
                ->tags(vec['foo'])
                ->getMultiple(vec['missing'], 'fallback'),
        );
        self::assertSame(
            dict['missing' => null],
            await $cache->memo()->tags(vec['foo'])->many(vec['missing']),
        );
    }

    public async function test_it_uses_correct_keys_when_retrieving_multiple_values_with_numeric_keys(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('10', 'Taylor', 60);
        await $cache->store()->tags(vec['foo'])->put('20', 'Tim', 60);
        self::assertSame(
            dict['10' => 'Taylor', '20' => 'Tim'],
            await $cache->memo()->tags(vec['foo'])->many(vec['10', '20']),
        );
        self::assertSame(
            dict['10' => 'Taylor', '20' => 'Tim'],
            await $cache->memo()->tags(vec['foo'])->many(vec['10', '20']),
        );
    }

    public async function test_it_uses_correct_keys_when_retrieving_partially_memoized_values_with_numeric_keys(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('10', 'Taylor', 60);
        await $cache->store()->tags(vec['foo'])->put('20', 'Tim', 60);
        self::assertSame(
            'Taylor',
            await $cache->memo()->tags(vec['foo'])->get('10'),
        );
        self::assertSame(
            dict['10' => 'Taylor', '20' => 'Tim'],
            await $cache->memo()->tags(vec['foo'])->many(vec['10', '20']),
        );
    }

    public async function test_it_does_not_memoize_default_values(
    ): Awaitable<void> {
        $cache = $this->cache()->memo()->tags(vec['foo']);
        self::assertSame('first', await $cache->get('missing', 'first'));
        self::assertSame('second', await $cache->get('missing', 'second'));
    }

    public async function test_mutations_forget_memoized_values(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('name', 'Tim', 60);
        await $cache->memo()->tags(vec['foo'])->get('name');

        await $cache->memo()->tags(vec['foo'])->forever('name', 'Taylor');
        self::assertSame(
            'Taylor',
            await $cache->memo()->tags(vec['foo'])->get('name'),
        );

        await $cache->store()->tags(vec['foo'])->put('name', 'Abigail', 60);
        await $cache->memo()->tags(vec['foo'])->touch('name', 60);
        self::assertSame(
            'Abigail',
            await $cache->memo()->tags(vec['foo'])->get('name'),
        );

        await $cache->store()->tags(vec['foo'])->put('name', 'Nuno', 60);
        await $cache->memo()->tags(vec['foo'])->get('name');
        await $cache->store()->tags(vec['foo'])->put('name', 'Jess', 60);
        self::assertFalse(
            await $cache->memo()->tags(vec['foo'])->add('name', 'Adam', 60),
        );
        self::assertSame(
            'Jess',
            await $cache->memo()->tags(vec['foo'])->get('name'),
        );
    }

    public async function test_clear_forgets_all_memoized_values(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->put('untagged', 'Tim', 60);
        await $cache->store()->tags(vec['foo'])->put('foo', 'Taylor', 60);
        await $cache->store()->tags(vec['bar'])->put('bar', 'Jess', 60);

        await $cache->memo()->get('untagged');
        await $cache->memo()->tags(vec['foo'])->get('foo');
        await $cache->memo()->tags(vec['bar'])->get('bar');

        await $cache->memo()->tags(vec['foo'])->clear();

        self::assertNull(await $cache->memo()->get('untagged'));
        self::assertNull(await $cache->memo()->tags(vec['foo'])->get('foo'));
        self::assertNull(await $cache->memo()->tags(vec['bar'])->get('bar'));
    }

    public async function test_store_flush_clears_existing_tagged_memoized_cache_instances_without_dispatching_tag_flush_events(
    ): Awaitable<void> {
        $cache = $this->cache();
        await $cache->store()->tags(vec['foo'])->put('name', 'Tim', 60);
        $memo = $cache->memo()->tags(vec['foo']);
        await $memo->get('name');
        $this->events = vec[];

        await $cache->memo()->flush();

        self::assertNull(await $memo->get('name'));
        foreach ($this->events as $event) {
            self::assertFalse(
                $event is CacheFlushing || $event is CacheFlushed,
            );
        }
    }

    public async function test_it_dispatches_decorated_driver_events_only(
    ): Awaitable<void> {
        $memo = $this->cache()->memo()->tags(vec['foo']);
        $this->events = vec[];

        await $memo->get('name');

        $events = \HH\Lib\Vec\filter($this->events, $e ==> $e is CacheEvent);
        self::assertCount(2, $events);
        $first = $events[0];
        $second = $events[1];
        self::assertTrue($first is RetrievingKey);
        self::assertTrue($second is CacheMissed);
        if ($first is RetrievingKey) {
            self::assertSame('array', $first->storeName);
            self::assertSame(vec['foo'], $first->tags);
        }
        if ($second is CacheMissed) {
            self::assertSame('array', $second->storeName);
            self::assertSame(vec['foo'], $second->tags);
        }
    }
}

<<__EntryPoint>>
async function laravel_cache_memoized_tagged_cache_test(): Awaitable<void> {
    await (new MemoizedTaggedCacheTest())->run();
}
