namespace Hacklar\Test\Laravel\Integration\Cache;

use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Cache\CacheManager;
use type Illuminate\Container\Container;
use type Illuminate\Redis\RedisManager;

/**
 * Port of laravel/framework tests/Integration/Cache/MemoizedTaggedCacheTest.php.
 *
 * Cache:: is a CacheManager whose default store is redis on the configured
 * server (TEST_LARAVEL_REDIS=1, as make test-redis sets), under a random
 * prefix per case instead of flushing the database; Cache::memo() is the
 * manager's memo(). Numbers are read back as the strings Redis returns,
 * as upstream's assertSame('1', ...) expects.
 *
 * Left out:
 * - test_put_supports_an_array_of_values and the get([...]) half of
 *   test_it_resolves_defaults_when_retrieving_multiple_tagged_values:
 *   put() and get() take one key; putMany() and many() take several.
 *   getMultiple()'s closure default is a value here.
 * - test_tagged_memoized_cache_uses_prefixes and
 *   test_memoized_keys_are_prefixed_with_tags: a tagged cache has no
 *   setPrefix(); the prefix is the store's.
 * - test_it_forwards_methods_supported_by_the_tagged_cache: the memoized
 *   tagged cache declares its methods; flushStale() is not among them.
 * - test_it_uses_correct_keys_when_retrieving_*_with_numeric_keys and
 *   test_it_supports_enum_keys: cache keys are strings.
 * - test_store_flush_clears_existing_tagged_memoized_cache_instances_without_dispatching_tag_flush_events
 *   and test_it_dispatches_decorated_driver_events_only: they listen with
 *   Event::listen('*'), where cache events go to the repository's typed
 *   dispatcher; the flush half is kept in
 *   test_it_flushes_tagged_memoized_values_when_the_store_is_flushed.
 *
 * Left out by name:
 * - Integer cache keys (keys are strings, and many() returns a dict keyed by
 *   string):
 *   test_it_uses_correct_keys_when_retrieving_multiple_values_with_numeric_keys,
 *   test_it_uses_correct_keys_when_retrieving_partially_memoized_values_with_numeric_keys.
 */
final class MemoizedTaggedCacheTest extends TestCase {
    private ?CacheManager $manager = null;

    <<__Override>>
    protected async function runTest(
        (function(): Awaitable<void>) $test,
    ): Awaitable<void> {
        if (\App\setting('TEST_LARAVEL_REDIS', '') !== '1') return;
        $app = new Container();
        $app->instance<RedisManager>(new RedisManager(\App\redis()));
        $this->manager = new CacheManager($app, shape(
            'default' => 'redis',
            'prefix' => 'memo-tagged-test-'.\bin2hex(\random_bytes(8)).':',
            'stores' => dict[
                'redis' => shape('driver' => 'redis'),
                'array' => shape('driver' => 'array'),
                'file' => shape(
                    'driver' => 'file',
                    'path' => \sys_get_temp_dir().'/memo-tagged-test',
                ),
            ],
        ));
        await parent::runTest($test);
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
        $live = $cache->store()->tags(vec['foo', 'bar']);
        await $live->put('name.0', 'Tim', 60);
        await $live->put('name.1', 'Taylor', 60);

        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $cache->memo()
                ->tags(vec['foo', 'bar'])
                ->getMultiple(vec['name.0', 'name.1']),
        );

        await $live->put('name.0', 'MacDonald', 60);
        await $live->put('name.1', 'Otwell', 60);

        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $cache->memo()
                ->tags(vec['foo', 'bar'])
                ->getMultiple(vec['name.0', 'name.1']),
        );
    }

    public async function test_it_can_flush_memoized_values_with_tags(
    ): Awaitable<void> {
        $cache = $this->cache();
        $live = $cache->store()->tags(vec['foo', 'bar']);
        await $live->put('name.0', 'Tim', 60);
        await $live->put('name.1', 'Taylor', 60);
        await $cache->memo()
            ->tags(vec['foo', 'bar'])
            ->getMultiple(vec['name.0', 'name.1']);

        await $live->flush();

        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $cache->memo()
                ->tags(vec['foo', 'bar'])
                ->getMultiple(vec['name.0', 'name.1']),
        );

        await $cache->memo()->tags(vec['foo', 'bar'])->flush();

        self::assertSame(
            dict['name.0' => null, 'name.1' => null],
            await $cache->memo()
                ->tags(vec['foo', 'bar'])
                ->getMultiple(vec['name.0', 'name.1']),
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
        await $cache->store()->tags(vec['foo', 'bar'])->put('name', 'Tim', 60);
        self::assertSame(
            'Tim',
            await $cache->memo()->tags(vec['foo', 'bar'])->get('name'),
        );

        await $cache->memo()->tags(vec['foo', 'bar'])->forget('name');

        self::assertNull(
            await $cache->store()->tags(vec['foo', 'bar'])->get('name'),
        );
        self::assertNull(
            await $cache->memo()->tags(vec['foo', 'bar'])->get('name'),
        );
    }

    public async function test_it_can_increment_and_decrement_memoized_values_with_tags(
    ): Awaitable<void> {
        $cache = $this->cache();
        $live = $cache->store()->tags(vec['foo', 'bar']);
        await $live->put('count', 1, 60);
        self::assertSame('1', await $live->get('count'));
        self::assertSame(
            '1',
            await $cache->memo()->tags(vec['foo', 'bar'])->get('count'),
        );

        await $cache->memo()->tags(vec['foo', 'bar'])->increment('count');

        self::assertSame('2', await $live->get('count'));
        self::assertSame(
            '2',
            await $cache->memo()->tags(vec['foo', 'bar'])->get('count'),
        );

        await $cache->memo()->tags(vec['foo', 'bar'])->decrement('count');

        self::assertSame('1', await $live->get('count'));
        self::assertSame(
            '1',
            await $cache->memo()->tags(vec['foo', 'bar'])->get('count'),
        );
    }

    public async function test_put_many_for_tagged_memo_driver(
    ): Awaitable<void> {
        $cache = $this->cache();
        $live = $cache->store()->tags(vec['foo', 'bar']);
        $memo = $cache->memo()->tags(vec['foo', 'bar']);

        await $memo->putMany(dict['name.0' => 'Tim', 'name.1' => 'Taylor'], 60);
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'Tim', 'name.1' => 'Taylor'],
            await $memo->getMultiple(vec['name.0', 'name.1']),
        );

        await $memo->putMany(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            60,
        );
        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $live->getMultiple(vec['name.0', 'name.1']),
        );
        self::assertSame(
            dict['name.0' => 'MacDonald', 'name.1' => 'Otwell'],
            await $memo->getMultiple(vec['name.0', 'name.1']),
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

    public async function test_error_thrown_when_tags_not_supported(
    ): Awaitable<void> {
        $thrown = null;
        try {
            await $this->cache()
                ->memo('file')
                ->tags(vec['foo', 'bar'])
                ->put('name', 'Tim', 60);
        } catch (\BadMethodCallException $e) {
            $thrown = $e;
        }
        self::assertSame(
            'This cache store does not support tagging.',
            $thrown?->getMessage(),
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
        $tagged = $cache->memo()->tags(vec['foo']);
        await $tagged->get('name');

        await $cache->memo()->flush();

        self::assertNull(await $cache->memo()->tags(vec['foo'])->get('name'));
        self::assertNull(await $tagged->get('name'));
    }

    public async function test_it_resolves_defaults_when_retrieving_multiple_tagged_values(
    ): Awaitable<void> {
        self::assertSame(
            dict['missing' => 'fallback'],
            await $this->cache()
                ->memo()
                ->tags(vec['foo'])
                ->getMultiple(vec['missing'], 'fallback'),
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
        $live = $cache->store()->tags(vec['foo']);
        $memo = () ==> $cache->memo()->tags(vec['foo']);

        await $live->put('name', 'Tim', 60);
        await $memo()->get('name');
        await $memo()->forever('name', 'Taylor');
        self::assertSame('Taylor', await $memo()->get('name'));

        await $live->put('name', 'Abigail', 60);
        await $memo()->touch('name', 60);
        self::assertSame('Abigail', await $memo()->get('name'));

        await $live->put('name', 'Nuno', 60);
        await $memo()->get('name');
        await $live->put('name', 'Jess', 60);
        self::assertFalse(await $memo()->add('name', 'Adam', 60));
        self::assertSame('Jess', await $memo()->get('name'));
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
}

<<__EntryPoint>>
async function laravel_integration_cache_memoized_tagged_cache_test(
): Awaitable<void> {
    await (new MemoizedTaggedCacheTest())->run();
}
